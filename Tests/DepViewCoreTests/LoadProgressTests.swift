import Foundation
import Testing
@testable import DepViewCore

/// A LoadProgress with a clock the test sets and output it can read, so nothing waits.
private final class ProgressProbe: Sendable {
    let progress: LoadProgress
    private let time: Locked<TimeInterval>
    private let printed: Locked<[String]>

    init(style: Style, width: Int = 200) {
        let time = Locked<TimeInterval>(100)
        let printed = Locked<[String]>([])
        self.time = time
        self.printed = printed
        progress = LoadProgress(style: style, width: { width }, clock: { time.withLock { $0 } },
                                write: { text in printed.withLock { $0.append(text) } })
    }

    /// What it has printed so far, one entry for each write.
    var output: [String] { printed.withLock { $0 } }

    func wait(_ seconds: TimeInterval) {
        time.withLock { $0 += seconds }
        progress.update()
    }
}

struct LoadProgressTests {
    private let clear = "\r\u{1B}[2K"

    @Test(arguments: [Style.plain, .ansi]) func quickRunsPrintNothing(style: Style) {
        let probe = ProgressProbe(style: style)
        probe.progress.begin("MyApp")
        probe.progress.swiftPrinted("Fetching https://github.com/apple/swift-nio.git")
        probe.wait(1.9)
        probe.progress.end()
        #expect(probe.output == [])
    }

    @Test func printsOnceWithoutATerminal() {
        let probe = ProgressProbe(style: .plain)
        probe.progress.begin("MyApp")
        probe.progress.swiftPrinted("Fetching https://github.com/apple/swift-nio.git")
        probe.wait(2)
        probe.progress.swiftPrinted("Fetching https://github.com/apple/swift-log.git")
        probe.wait(1)
        probe.wait(60)
        probe.progress.end()
        #expect(probe.output == ["Swift is downloading MyApp's packages. The first run can take a few minutes.\n"])
    }

    // SwiftPM can take longer than two seconds before it starts to download.
    @Test func aDownloadThatStartsLateGetsItsOwnLine() {
        let probe = ProgressProbe(style: .plain)
        probe.progress.begin("MyApp")
        probe.wait(2)
        probe.wait(1)
        probe.progress.swiftPrinted("Fetching https://github.com/apple/swift-nio.git")
        probe.wait(1)
        probe.progress.swiftPrinted("Fetched https://github.com/apple/swift-nio.git (1.25s)")
        probe.wait(1)
        #expect(probe.output == ["Swift is reading MyApp's packages.\n",
                                 "Swift is downloading MyApp's packages. The first run can take a few minutes.\n"])
    }

    @Test(arguments: [
        ("Fetching https://github.com/apple/swift-nio.git", true),
        ("Downloading binary artifact https://example.com/Kit.xcframework.zip", true),
        ("Fetching https://github.com/apple/swift-nio.git from cache", false),
        ("Fetching binary artifact https://example.com/Kit.xcframework.zip from cache", false),
        ("Fetching /Users/dev/Kit", false),
        ("Updating https://github.com/apple/swift-nio.git", false),
        ("Computing version for https://github.com/apple/swift-nio.git", false),
    ])
    func saysDownloadingOnlyForDownloads(line: String, isDownload: Bool) throws {
        let probe = ProgressProbe(style: .plain)
        probe.progress.begin("MyApp")
        probe.progress.swiftPrinted(line)
        probe.wait(2)
        #expect(probe.output.count == 1)
        #expect(try #require(probe.output.first).hasPrefix("Swift is \(isDownload ? "downloading" : "reading") MyApp's packages."))
    }

    @Test func updatesInPlaceInATerminal() {
        let probe = ProgressProbe(style: .ansi)
        probe.progress.begin("MyApp")
        probe.wait(2)
        probe.progress.swiftPrinted("Fetching https://github.com/apple/swift-nio.git")
        probe.wait(1.5)
        probe.progress.end()
        let rest = " The first run can take a few minutes."
        #expect(probe.output == [
            clear + Style.ansi.dim("Swift is reading MyApp's packages (2 s)."),
            clear + Style.ansi.dim("Swift is downloading MyApp's packages (3 s, swift-nio)." + rest),
            clear,
        ])
    }

    // Several packages download at once. The one that started first is the one to wait for.
    @Test func showsAPackageThatIsStillOnItsWay() throws {
        let probe = ProgressProbe(style: .ansi)
        probe.progress.begin("MyApp")
        for line in ["Fetching https://github.com/apple/swift-nio.git", "Fetching git@github.com:dev/kit.git",
                     "[1/70889] Fetching swift-nio, kit", "Fetching /Users/dev/Local",
                     "Fetched https://github.com/apple/swift-nio.git (1.25s)", "", "{"] {
            probe.progress.swiftPrinted(line)
        }
        probe.wait(2)
        probe.progress.swiftPrinted("Fetched git@github.com:dev/kit.git from cache (0.51s)")
        probe.wait(1)
        probe.progress.swiftPrinted("Fetched /Users/dev/Local (0.07s)")
        probe.wait(1)
        #expect(probe.output.count == 3)
        #expect(probe.output[0].contains("(2 s, kit)"))
        #expect(probe.output[1].contains("(3 s, Local)"))
        #expect(probe.output[2].contains("(4 s)"))
    }

    // A line that wraps can't be cleared, so it's cut to the terminal's width.
    @Test func fitsOnOneRow() throws {
        let probe = ProgressProbe(style: .ansi, width: 68)
        probe.progress.begin("MyApp")
        probe.progress.swiftPrinted("Fetching https://github.com/dev/kit")
        probe.wait(2)
        let line = "Swift is downloading MyApp's packages (2 s, kit). The first run…"
        #expect(line.count == 64)  // "The first run can…" would need 68, and one column stays free.
        #expect(probe.output == [clear + Style.ansi.dim(line)])
    }

    @Test func controlCharactersInNamesArentPrinted() {
        let probe = ProgressProbe(style: .plain)
        probe.progress.begin("My\u{1B}[2JApp\n")
        probe.wait(2)
        #expect(probe.output == ["Swift is reading My[2JApp's packages.\n"])
    }

    @Test func nothingIsPrintedAfterTheEnd() {
        let probe = ProgressProbe(style: .ansi)
        probe.progress.begin("MyApp")
        probe.wait(2)
        probe.progress.end()
        probe.wait(1)
        probe.progress.end()
        #expect(probe.output == [clear + Style.ansi.dim("Swift is reading MyApp's packages (2 s)."), clear])
    }
}

/// Runs the depview binary that `swift test` builds, with a stand-in for `swift` that a shell
/// script plays, so the runs take as long as the test wants and never touch the network.
struct SlowRunTests {
    private static let answer = """
        {"identity": "app", "name": "App", "url": "/App", "version": "unspecified", "dependencies": []}
        """

    /// An App package, and depview ready to run `tree` on it with `script` as `swift`.
    private func slowRun(swift script: String) throws -> (process: Process, app: URL) {
        let folder = try temporaryFolder()
        let app = folder.appendingPathComponent("App"), tools = folder.appendingPathComponent("bin")
        for new in [app, tools] { try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true) }
        try Data().write(to: app.appendingPathComponent("Package.swift"))
        let swift = tools.appendingPathComponent("swift")
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: swift)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: swift.path)

        let process = Process()
        process.executableURL = try binary()
        process.arguments = ["tree", app.path]
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = tools.path + ":/usr/bin:/bin"
        environment["CFFIXED_USER_HOME"] = folder.path
        process.environment = environment
        return (process, app)
    }

    /// In the build folder, a few levels above the test resources, as in MigrateCommandTests.
    private func binary() throws -> URL {
        let folders = sequence(first: Bundle.module.bundleURL) { $0.deletingLastPathComponent() }.dropFirst().prefix(5)
        return try #require(folders.map { $0.appendingPathComponent("depview") }.first {
            var isFolder: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0.path, isDirectory: &isFolder) && !isFolder.boolValue
        })
    }

    @Test func aSlowRunSaysWhatItWaitsForOnStderr() throws {
        let (process, app) = try slowRun(swift: "echo 'Fetching https://github.com/dev/kit' >&2; sleep 3; echo '\(Self.answer)'")
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let printed = output.fileHandleForReading.readDataToEndOfFile()
        let progress = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(String(decoding: printed, as: UTF8.self) == "App  no dependencies\n")
        #expect(String(decoding: progress, as: UTF8.self)
                == "Swift is downloading App's packages. The first run can take a few minutes.\n")
    }

    // swift has a process group of its own, so without depview's help it would go on downloading.
    // The second script is a swift that doesn't listen, with a git that would go on without it.
    @Test(.timeLimit(.minutes(1)), arguments: [
        "echo $$ > pids; mv pids started; exec sleep 50",
        "trap '' INT; sleep 50 & echo $$ $! > pids; mv pids started; wait",
    ])
    func stoppingDepviewStopsSwift(script: String) throws {
        let (process, app) = try slowRun(swift: "echo changed > Package.resolved; \(script)")
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        let resolvedFile = app.appendingPathComponent("Package.resolved")
        try Data("the project's own".utf8).write(to: resolvedFile)
        let errors = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        try process.run()
        let started = app.appendingPathComponent("started")
        while !FileManager.default.fileExists(atPath: started.path) { usleep(20_000) }
        let swift = try String(contentsOf: started, encoding: .utf8).split(whereSeparator: \.isWhitespace)
            .compactMap { pid_t($0) }
        #expect(!swift.isEmpty && swift.allSatisfy { kill($0, 0) == 0 })

        process.interrupt()
        process.waitUntilExit()
        #expect(process.terminationReason == .uncaughtSignal)
        #expect(process.terminationStatus == SIGINT)
        // A process that lost its parent is gone a moment after it's killed.
        for _ in 0..<50 where swift.contains(where: { kill($0, 0) == 0 }) { usleep(20_000) }
        #expect(swift.allSatisfy { kill($0, 0) == -1 })
        #expect(try String(contentsOf: resolvedFile, encoding: .utf8) == "the project's own")
        // Nothing about the swift command that was cut short.
        let printed = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(!printed.contains("Error"))
    }
}
