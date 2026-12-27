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
        try process.run()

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
