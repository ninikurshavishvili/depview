import Foundation

/// Runs `swift` subcommands.
enum SwiftCLI {
    /// Runs `swift <arguments>` in a folder and returns what it printed to stdout. `onLine`
    /// gets each line it prints, to stdout or stderr, while it's still running.
    static func run(_ arguments: [String], in folder: URL,
                    onLine: @escaping @Sendable (String) -> Void = { _ in }) throws -> Data {
        try run(command: ["swift"] + arguments, in: folder, onLine: onLine)
    }

    static func run(command: [String], in folder: URL, onLine: @escaping @Sendable (String) -> Void) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = command
        process.currentDirectoryURL = folder

        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        // A process gets a process group of its own, so Ctrl-C reaches depview but not swift.
        let interruption = try Interruption.shared.add({ stop(process) }, after: process.run)
        defer { Interruption.shared.remove(interruption) }

        // stderr gets a thread of its own: reading two pipes one after the other deadlocks
        // when the unread one fills up.
        let errorText = Locked(Data())
        let errorsRead = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            let text = readLines(from: errors.fileHandleForReading, onLine: onLine)
            errorText.withLock { $0 = text }
            errorsRead.signal()
        }
        let data = readLines(from: output.fileHandleForReading, onLine: onLine)
        errorsRead.wait()
        process.waitUntilExit()

        switch process.terminationStatus {
        case 0:
            return data
        case 127:  // env couldn't find swift
            throw DepViewError.swiftNotFound
        default:
            let text = String(decoding: errorText.withLock { $0 }, as: UTF8.self)
            throw DepViewError.swiftCommandFailed(output: errorLines(in: text))
        }
    }

    /// Ctrl-C for `swift`, which then stops the git commands it started. If it takes longer than
    /// two seconds, depview kills them all.
    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.interrupt()
        for _ in 0..<100 where process.isRunning { usleep(20_000) }
        guard process.isRunning else { return }
        // Listed first: once its parent is gone, nothing tells a process belonged to it.
        for id in [process.processIdentifier] + descendants(of: process.processIdentifier) { kill(id, SIGKILL) }
    }

    /// The processes a process started, and the ones those started.
    private static func descendants(of parent: pid_t) -> [pid_t] {
        var children = [pid_t](repeating: 0, count: 256)
        let count = proc_listchildpids(parent, &children, Int32(children.count * MemoryLayout<pid_t>.size))
        return children.prefix(Int(max(count, 0))).flatMap { [$0] + descendants(of: $0) }
    }

    /// Everything in a pipe until it's closed, calling `onLine` for each line as it arrives.
    private static func readLines(from pipe: FileHandle, onLine: (String) -> Void) -> Data {
        var all = Data()
        var lineStart = 0
        while true {
            let new = pipe.availableData  // Waits until there's something, and is empty at the end.
            guard !new.isEmpty else { return all }
            all.append(new)
            while let lineEnd = all[lineStart...].firstIndex(of: UInt8(ascii: "\n")) {
                onLine(String(decoding: all[lineStart..<lineEnd], as: UTF8.self))
                lineStart = lineEnd + 1
            }
        }
    }

    /// The error lines in what SwiftPM printed, without the compiler command it adds to a
    /// broken manifest's error, the code excerpts, or warnings. All of it if there are none.
    static func errorLines(in output: String) -> String {
        let lines = output.split(separator: "\n").map(String.init).filter { line in
            // Excerpt lines start with spaces or "6 |"; file errors with a path.
            guard let first = line.first, !first.isWhitespace, !first.isNumber else { return false }
            return line.hasPrefix("error:") || line.contains(": error:")
        }
        guard !lines.isEmpty else { return output.trimmingCharacters(in: .whitespacesAndNewlines) }
        return lines
            .map { $0.replacing(#/ \(compiled with: \[.*\]\)/#, with: "") }
            .joined(separator: "\n")
    }
}

/// Cleans up when depview is stopped with Ctrl-C, or by closing the terminal: `defer` doesn't
/// run then. Afterwards the signal ends depview the way it always does.
final class Interruption: @unchecked Sendable {
    static let shared = Interruption()

    private let lock = NSLock()
    private var cleanups: [(id: Int, run: @Sendable () -> Void)] = []
    private var lastID = 0
    private var sources: [any DispatchSourceSignal] = []

    /// Runs `start`, and from then on `cleanup` if depview is stopped. The last one added runs
    /// first, like `defer`. Nothing can stop depview between the two.
    func add(_ cleanup: @escaping @Sendable () -> Void, after start: () throws -> Void) rethrows -> Int {
        lock.lock()
        defer { lock.unlock() }
        if sources.isEmpty { listen() }
        try start()
        lastID += 1
        cleanups.append((lastID, cleanup))
        return lastID
    }

    /// While depview is being stopped this never returns, so the work that was interrupted
    /// can't go on and report an error of its own.
    func remove(_ id: Int) {
        lock.withLock { cleanups.removeAll { $0.id == id } }
    }

    private func listen() {
        for number in [SIGINT, SIGTERM, SIGHUP] {
            // Under nohup, SIGHUP is ignored, and stays that way.
            var current = sigaction()
            sigaction(number, nil, &current)
            guard unsafeBitCast(current.__sigaction_u.__sa_handler, to: Int.self) != Self.ignored else { continue }
            // An empty handler rather than SIG_IGN, which the processes depview starts would inherit.
            signal(number) { _ in }
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler { [self] in stop(number) }
            source.resume()
            sources.append(source)
        }
    }

    /// SIG_IGN as a number, since C function pointers can't be compared.
    private static let ignored = 1

    private func stop(_ number: Int32) {
        lock.lock()  // Never unlocked: see remove(_:).
        for cleanup in cleanups.reversed() { cleanup.run() }
        signal(number, SIG_DFL)
        kill(getpid(), number)
        sleep(1)
        _exit(128 + number)
    }
}
