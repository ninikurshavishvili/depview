import Foundation
import Testing
@testable import DepViewCore

/// Runs the depview binary that `swift test` builds next to the test bundle, to check
/// `depview open` from end to end. A stand-in for macOS's `open` comes first in PATH, so no
/// test opens a browser.
struct OpenCommandTests {
    private struct Run {
        let output: String
        let errors: String
        let exitCode: Int32
        /// What the stand-in for `open` was given; nil when nothing was opened.
        let opened: [String]?
        let home: URL

        var cache: URL { home.appendingPathComponent("Library/Caches/depview") }
        func remove() { try? FileManager.default.removeItem(at: home) }
    }

    /// See `MigrateCommandTests.binary()`.
    private static func binary() throws -> URL {
        var folder = Bundle.module.bundleURL
        for _ in 0..<5 {
            folder.deleteLastPathComponent()
            let candidate = folder.appendingPathComponent("depview")
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isFolder), !isFolder.boolValue,
               FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        Issue.record("No depview binary above \(Bundle.module.bundleURL.path); swift test builds one.")
        throw CancellationError()
    }

    /// Runs depview with its own home folder, and an `open` that exits with `openExitCode`.
    private func depview(_ arguments: [String], openExitCode: Int = 0) throws -> Run {
        let home = try temporaryFolder()
        let tools = home.appendingPathComponent("tools"), log = home.appendingPathComponent("opened.txt")
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        let open = tools.appendingPathComponent("open")
        try Data("#!/bin/sh\nprintf '%s\\n' \"$@\" > \"$OPEN_LOG\"\nexit \(openExitCode)\n".utf8).write(to: open)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: open.path)

        let process = Process()
        process.executableURL = try Self.binary()
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["CFFIXED_USER_HOME"] = home.path
        environment["PATH"] = "\(tools.path):\(environment["PATH"] ?? "/usr/bin:/bin")"
        environment["OPEN_LOG"] = log.path
        process.environment = environment
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let out = output.fileHandleForReading.readDataToEndOfFile()
        let err = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let opened = (try? String(contentsOf: log, encoding: .utf8))?.split(separator: "\n").map(String.init)
        return Run(output: String(decoding: out, as: UTF8.self), errors: String(decoding: err, as: UTF8.self),
                   exitCode: process.terminationStatus, opened: opened, home: home)
    }

    // US-13/AC1
    @Test func writesThePageOpensItAndSaysWhereItIs() throws {
        let folder = try podsProject("pods-firebase")
        defer { removePodsProject(folder) }
        let run = try depview(["open", folder.path])
        defer { run.remove() }
        #expect(run.exitCode == 0)
        #expect(run.errors.isEmpty)
        let file = run.cache.appendingPathComponent("MyApp.html")
        #expect(run.output == "Opened \(file.path)\n")
        #expect(run.opened?.last == file.path)
        #expect(try String(contentsOf: file, encoding: .utf8).contains("<title>MyApp · depview</title>"))
        // The project's folder stays as it was.
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["Podfile.lock"])
    }

    // US-13/AC2
    @Test func outputWritesTheFileWithoutOpeningIt() throws {
        let folder = try podsProject("pods-firebase")
        defer { removePodsProject(folder) }
        let file = folder.appendingPathComponent("graph.html")
        let run = try depview(["open", folder.path, "--output", file.path])
        defer { run.remove() }
        #expect(run.exitCode == 0)
        #expect(run.output == "Wrote \(file.path)\n")
        #expect(run.opened == nil)
        #expect(!FileManager.default.fileExists(atPath: run.cache.path))
        #expect(try String(contentsOf: file, encoding: .utf8).hasPrefix("<!DOCTYPE html>"))
    }

    // US-13/AC6, NFR-08: pods-external.lock has a pod from a folder.
    @Test func thePageHasNoPathFromThisMac() throws {
        let folder = try podsProject("pods-external")
        defer { removePodsProject(folder) }
        let file = folder.appendingPathComponent("graph.html")
        let run = try depview(["open", folder.path, "-o", file.path])
        defer { run.remove() }
        let html = try String(contentsOf: file, encoding: .utf8)
        #expect(html.contains("local · pod"))
        for path in [folder.path, folder.deletingLastPathComponent().lastPathComponent, NSHomeDirectory(), run.home.path] {
            #expect(!html.contains(path), "\(path)")
        }
    }

    // US-13/AC8
    @Test func twoRunsWriteTheSameFile() throws {
        let folder = try podsProject("pods-firebase")
        defer { removePodsProject(folder) }
        let files = ["a.html", "b.html"].map(folder.appendingPathComponent)
        for file in files { try depview(["open", folder.path, "-o", file.path]).remove() }
        #expect(try Data(contentsOf: files[0]) == Data(contentsOf: files[1]))
    }

    // US-14/AC4, AC5: with depview's own list, and without the network.
    @Test func podsGetAMigrationView() throws {
        let folder = try podsProject("migrate-mixed")
        defer { removePodsProject(folder) }
        let file = folder.appendingPathComponent("graph.html")
        let run = try depview(["open", folder.path, "-o", file.path])
        defer { run.remove() }
        #expect(run.errors.isEmpty)
        let html = try String(contentsOf: file, encoding: .utf8)
        #expect(html.contains("MyApp: 9 of 12 pods can move to Swift Package Manager now."))
        #expect(html.contains("Run depview migrate to look online"))
    }

    @Test func saysWhereThePageIsWhenNoBrowserOpens() throws {
        let folder = try podsProject("pods-tiny")
        defer { removePodsProject(folder) }
        let run = try depview(["open", folder.path], openExitCode: 1)
        defer { run.remove() }
        let file = run.cache.appendingPathComponent("MyApp.html")
        #expect(run.exitCode == 2)
        #expect(run.output.isEmpty)
        #expect(run.errors.hasPrefix("Error: Couldn't open a browser. The page is in \(file.path)\nHint: "))
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aFolderThatDoesntExistExitsWith1() throws {
        let folder = try podsProject("pods-tiny")
        defer { removePodsProject(folder) }
        let file = folder.appendingPathComponent("missing/graph.html")
        let run = try depview(["open", folder.path, "-o", file.path])
        defer { run.remove() }
        #expect(run.exitCode == 1)
        #expect(run.errors.hasPrefix("Error: Couldn't write \(file.path).\nHint: "))
    }

    @Test func helpExplainsTheCommand() throws {
        let run = try depview(["open", "--help"])
        defer { run.remove() }
        #expect(run.exitCode == 0)
        for text in ["--output", "browser", "without a network", "--derived-data", "--subspecs"] {
            #expect(run.output.contains(text), "\(text)")
        }
    }
}
