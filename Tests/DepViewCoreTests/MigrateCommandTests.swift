import Foundation
import Testing
@testable import DepViewCore

/// Runs the depview binary that `swift test` builds next to the test bundle, to check
/// `depview migrate` from end to end: arguments, output and exit codes.
struct MigrateCommandTests {
    private struct Run {
        let output: String
        let errors: String
        let exitCode: Int32
    }

    /// The depview binary in the build folder. Where the test resources sit depends on the
    /// toolchain (.build/debug/…bundle, or …/Debug/DepViewCoreTests.xctest/Contents/Resources),
    /// so this looks in each folder above them.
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

    private func depview(_ arguments: [String]) throws -> Run {
        let binary = try Self.binary()
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["NO_COLOR"] = "1"
        process.environment = environment
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let out = output.fileHandleForReading.readDataToEndOfFile()
        let err = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Run(output: String(decoding: out, as: UTF8.self), errors: String(decoding: err, as: UTF8.self),
                   exitCode: process.terminationStatus)
    }

    // With depview's own mapping table, which covers Alamofire, Charts, Firebase and Moya.
    @Test func printsTheReport() throws {
        let folder = try podsProject("migrate-mixed")
        defer { removePodsProject(folder) }
        let run = try depview(["migrate", folder.path, "--offline"])
        #expect(run.exitCode == 0)
        #expect(run.output.hasPrefix("MyApp: 9 of 12 pods can move to Swift Package Manager now.\n"))
        #expect(run.output.contains("~ Partial (1)\n  Moya 9.0.0"))
        // The temporary folder is under /var, a link into /private.
        #expect(run.output.contains("→ Add a Package.swift to ../MyLib."))
        #expect(run.errors.isEmpty)
    }

    @Test func takesThePodfileLockItself() throws {
        let folder = try podsProject("migrate-mixed")
        defer { removePodsProject(folder) }
        let run = try depview(["migrate", folder.appendingPathComponent("Podfile.lock").path, "--json"])
        #expect(run.exitCode == 0)
        let document = try JSONSerialization.jsonObject(with: Data(run.output.utf8)) as? [String: Any]
        #expect(document?["project"] as? String == "MyApp")
    }

    @Test func printsMarkdown() throws {
        let folder = try podsProject("migrate-mixed")
        defer { removePodsProject(folder) }
        let run = try depview(["migrate", folder.path, "--markdown"])
        #expect(run.exitCode == 0)
        #expect(run.output.hasPrefix("**MyApp: 9 of 12 pods can move to Swift Package Manager now.**\n"))
    }

    // An Unknown pod isn't a failure (D-08).
    @Test func unknownPodsStillExitWith0() throws {
        let folder = try podsProject(lockFile: """
            PODS:
              - SomethingNew (1.0.0)

            DEPENDENCIES:
              - SomethingNew (~> 1.0)

            COCOAPODS: 1.15.2
            """)
        defer { removePodsProject(folder) }
        let run = try depview(["migrate", folder.path])
        #expect(run.exitCode == 0)
        #expect(run.output.contains("? Unknown (1)"))
    }

    @Test func folderWithoutAPodfileLockExitsWith1() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let run = try depview(["migrate", folder.path])
        #expect(run.exitCode == 1)
        #expect(run.errors.hasPrefix("Error: No Podfile.lock in \(folder.path).\nHint: "))
        #expect(run.output.isEmpty)
    }

    // D-08: a wrong command line is 64.
    @Test func markdownAndJSONTogetherExitWith64() throws {
        let folder = try podsProject("migrate-mixed")
        defer { removePodsProject(folder) }
        let run = try depview(["migrate", folder.path, "--markdown", "--json"])
        #expect(run.exitCode == 64)
        #expect(run.output.isEmpty)
    }

    @Test func helpExplainsTheCommand() throws {
        let run = try depview(["migrate", "--help"])
        #expect(run.exitCode == 0)
        for text in ["--offline", "--markdown", "--json", "--verbose", "--no-color", "Podfile.lock"] {
            #expect(run.output.contains(text), "\(text)")
        }
    }
}
