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

    /// Runs depview with its own home folder, so it doesn't read this Mac's cache. Every run
    /// that reads a lock file is `--offline`: tests never touch the network.
    private func depview(_ arguments: [String], home: URL? = nil) throws -> Run {
        let ownHome = try home == nil ? temporaryFolder() : nil
        defer { if let ownHome { try? FileManager.default.removeItem(at: ownHome) } }
        let binary = try Self.binary()
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["NO_COLOR"] = "1"
        environment["CFFIXED_USER_HOME"] = (home ?? ownHome)?.path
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
        let run = try depview(["migrate", folder.appendingPathComponent("Podfile.lock").path, "--offline", "--json"])
        #expect(run.exitCode == 0)
        let document = try JSONSerialization.jsonObject(with: Data(run.output.utf8)) as? [String: Any]
        #expect(document?["project"] as? String == "MyApp")
    }

    @Test func printsMarkdown() throws {
        let folder = try podsProject("migrate-mixed")
        defer { removePodsProject(folder) }
        let run = try depview(["migrate", folder.path, "--offline", "--markdown"])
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
        let run = try depview(["migrate", folder.path, "--offline"])
        #expect(run.exitCode == 0)
        #expect(run.output.contains("? Unknown (1)"))
    }

    // US-10/AC8: each run is a new process, which walks sets and dictionaries in another order.
    @Test func aPodCycleGivesTheSameReportOnEveryRun() throws {
        let folder = try podsProject(lockFile: """
            PODS:
              - Alamofire (5.8.1):
                - Circle
              - Circle (1.0.0):
                - Kingfisher
              - Kingfisher (7.0.0):
                - Circle

            DEPENDENCIES:
              - Alamofire (~> 5.8)

            COCOAPODS: 1.15.2
            """)
        defer { removePodsProject(folder) }
        let first = try depview(["migrate", folder.path, "--offline", "--json"])
        #expect(first.exitCode == 0)
        for _ in 0..<7 {
            let next = try depview(["migrate", folder.path, "--offline", "--json"])
            #expect(next.output == first.output)
        }
    }

    @Test func folderWithoutAPodfileLockExitsWith1() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let run = try depview(["migrate", folder.path, "--offline"])
        #expect(run.exitCode == 1)
        #expect(run.errors.hasPrefix("Error: No Podfile.lock in \(folder.path).\nHint: "))
        #expect(run.output.isEmpty)
    }

    // D-08: a wrong command line is 64.
    @Test func markdownAndJSONTogetherExitWith64() throws {
        let folder = try podsProject("migrate-mixed")
        defer { removePodsProject(folder) }
        let run = try depview(["migrate", folder.path, "--offline", "--markdown", "--json"])
        #expect(run.exitCode == 64)
        #expect(run.output.isEmpty)
    }

    // FR-12: --offline still uses answers from the last 24 hours.
    @Test func offlineUsesTheCache() throws {
        let folder = try podsProject("migrate-mixed")
        let home = try homeWithCachedLegacyKit()
        defer { removePodsProject(folder); try? FileManager.default.removeItem(at: home) }
        let run = try depview(["migrate", folder.path, "--offline"], home: home)
        #expect(run.exitCode == 0)
        #expect(run.output.contains("✗ No SwiftPM (1)\n  LegacyKit 1.4.0"))
        #expect(run.errors.isEmpty)
    }

    // US-07/AC1, AC2, AC3. In migrate-mixed.lock, with LegacyKit No SwiftPM, no pod is Unknown.
    @Test(arguments: [
        (["no-swiftpm"], "Error: 1 pod is No SwiftPM: LegacyKit."),
        (["partial", "no-swiftpm"], "Error: 2 pods are No SwiftPM or Partial: LegacyKit, Moya."),
        (["abandoned"], nil),
        (["abandoned", "unknown"], nil),
    ] as [([String], String?)])
    func failOnExitsWith1AfterTheReport(statuses: [String], error: String?) throws {
        let folder = try podsProject("migrate-mixed")
        let home = try homeWithCachedLegacyKit()
        defer { removePodsProject(folder); try? FileManager.default.removeItem(at: home) }
        let run = try depview(["migrate", folder.path, "--offline"] + statuses.flatMap { ["--fail-on", $0] }, home: home)
        #expect(run.exitCode == (error == nil ? 0 : 1))
        #expect(run.output.hasPrefix("MyApp: 9 of 12 pods can move to Swift Package Manager now.\n"))
        #expect(run.errors.split(separator: "\n").first.map(String.init) == error)
    }

    // US-10/AC7: a waiting pod is Ready to --fail-on, with the same exit codes as in 1.4.0.
    @Test func failOnTreatsWaitingPodsAsReady() throws {
        let folder = try podsProject("migrate-waiting")
        defer { removePodsProject(folder) }
        for status in MigrationStatus.allCases {
            let run = try depview(["migrate", folder.path, "--offline", "--fail-on", status.rawValue])
            #expect(run.exitCode == (status == .ready || status == .unknown ? 1 : 0), "\(status)")
            #expect(run.output.hasPrefix("MyApp: 2 of 9 pods can move to Swift Package Manager now.\n5 more wait for other pods.\n"))
        }
        let ready = try depview(["migrate", folder.path, "--offline", "--fail-on", "ready"])
        #expect(ready.errors.hasPrefix("Error: 7 pods are Ready: "))
    }

    // US-11/AC6: text, and a checklist with --markdown. The same on two runs.
    @Test(arguments: [([], "\n✓ Move now (1 step)\n  1. Move together: Alamofire 5.8.1 and Moya 14.0.0\n     They share Alamofire.\n"),
                      (["--markdown"], "\n- [ ] **Move together: Alamofire 5.8.1 and Moya 14.0.0** They share Alamofire.\n")] as [([String], String)])
    func printsThePlan(options: [String], expected: String) throws {
        let folder = try podsProject("migrate-waiting")
        defer { removePodsProject(folder) }
        let run = try depview(["migrate", folder.path, "--offline", "--plan"] + options)
        #expect(run.exitCode == 0)
        #expect(run.output.contains(expected))
        #expect(run.errors.isEmpty)
        let again = try depview(["migrate", folder.path, "--offline", "--plan"] + options)
        #expect(again.output == run.output)
    }

    // US-11/AC6: the JSON already has waitsFor.
    @Test func planAsJSONExitsWith64AndAHint() throws {
        let run = try depview(["migrate", "--offline", "--plan", "--json"])
        #expect(run.exitCode == 64)
        #expect(run.output.isEmpty)
        #expect(run.errors.contains("\nHint: "))
        #expect(run.errors.contains("waitsFor"))
    }

    // --plan prints instead of the report; --fail-on still checks the pods.
    @Test func planWorksWithFailOn() throws {
        let folder = try podsProject("migrate-waiting")
        defer { removePodsProject(folder) }
        let run = try depview(["migrate", folder.path, "--offline", "--plan", "--fail-on", "unknown"])
        #expect(run.exitCode == 1)
        #expect(run.output.contains("Then solve (2)\n  LegacyAnalytics 2.1.0\n    holds back 4 pods\n"))
    }

    @Test func failOnAnUnknownStatusExitsWith64() throws {
        let run = try depview(["migrate", "--offline", "--fail-on", "broken"])
        #expect(run.exitCode == 64)
        #expect(run.errors.contains("no-swiftpm"))
    }

    @Test func offlineAndRefreshTogetherExitWith64() throws {
        let run = try depview(["migrate", "--offline", "--refresh"])
        #expect(run.exitCode == 64)
        #expect(run.output.isEmpty)
    }

    /// A home folder whose cache says LegacyKit, in migrate-mixed.lock, has no Swift package.
    private func homeWithCachedLegacyKit() throws -> URL {
        let home = try temporaryFolder()
        let pod = PodToCheck(name: "LegacyKit", version: "1.4.0", origin: .publicSpecs)
        let facts = PodFacts(repositoryURL: "https://github.com/acme/LegacyKit", swiftPackage: PodFacts.SwiftPackage.none, lastPush: Date())
        try FactsCache(folder: home.appendingPathComponent("Library/Caches/depview")).save(["LegacyKit": facts], for: [pod])
        return home
    }

    @Test func helpExplainsTheCommand() throws {
        let run = try depview(["migrate", "--help"])
        #expect(run.exitCode == 0)
        for text in ["--offline", "--refresh", "--fail-on", "--plan", "GITHUB_TOKEN", "--markdown", "--json", "--verbose", "--no-color", "Podfile.lock"] {
            #expect(run.output.contains(text), "\(text)")
        }
    }
}
