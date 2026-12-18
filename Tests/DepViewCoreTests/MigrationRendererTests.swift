import Foundation
import Testing
@testable import DepViewCore

struct MigrationRendererTests {
    private func report(project: String = "MyApp", _ items: [(String, MigrationStatus)]) -> MigrationReport {
        MigrationReport(project: project, items: items.map { pod, status in
            MigrationItem(pod: pod, version: "1.0.0", status: status, reason: "reason", packageURL: nil,
                          products: [], nextStep: "Next step.")
        })
    }

    // US-05/AC2: grouped by status, worst first; every pod that isn't Ready has a next step.
    @Test func textReport() throws {
        try expectSnapshot(MigrationRenderer().text(migrationReport()), named: "migrate-mixed.migrate.txt")
    }

    // Ready pods get their next step with --verbose.
    @Test func verboseTextReport() throws {
        let lines = MigrationRenderer(verbose: true).text(try migrationReport()).components(separatedBy: "\n")
        let alamofire = try #require(lines.firstIndex { $0.hasPrefix("  Alamofire 5.8.1 ") })
        #expect(lines[alamofire + 1].trimmingCharacters(in: .whitespaces)
                == "→ Add github.com/Alamofire/Alamofire, product")
        #expect(lines[alamofire + 2].trimmingCharacters(in: .whitespaces) == "Alamofire, from 5.8.1.")
        #expect(!MigrationRenderer().text(try migrationReport()).contains("→ Add github.com/Alamofire"))
    }

    // D-04: the status's symbol and word are there without colour; colour comes on top.
    @Test func statusesHaveTheirColors() throws {
        let text = MigrationRenderer(style: .ansi).text(try migrationReport())
        #expect(text.contains("\u{1B}[33m~ Partial (1)\u{1B}[0m"))
        #expect(text.contains("\u{1B}[35m⌂ Local (1)\u{1B}[0m"))
        #expect(text.contains("\u{1B}[2m? Unknown (1)\u{1B}[0m"))
        #expect(text.contains("\u{1B}[32m✓ Ready (9)\u{1B}[0m"))
        #expect(text.hasPrefix("\u{1B}[1mMyApp\u{1B}[0m: 9 of 12 pods"))
    }

    @Test func plainTextHasNoEscapeCodes() throws {
        #expect(!MigrationRenderer().text(try migrationReport()).contains("\u{1B}"))
    }

    // D-11.
    @Test func linesFitIn80Columns() throws {
        let text = MigrationRenderer(verbose: true).text(try migrationReport())
        for line in text.split(separator: "\n") {
            #expect(line.count <= 80, "\(line)")
        }
    }

    // US-05/AC7: a long name gets a line of its own, so it doesn't push everyone's details right.
    @Test func longNamesGetALineOfTheirOwn() {
        let text = MigrationRenderer().text(report([("AlignedCollectionViewFlowLayout", .unknown), ("Short", .unknown),
                                                     ("ExactlyTwentyEightCols", .unknown)]))
        let lines = text.components(separatedBy: "\n")
        let column = String(repeating: " ", count: 32)
        #expect(lines.contains("  AlignedCollectionViewFlowLayout 1.0.0"))
        #expect(lines.contains("\(column)reason"))
        #expect(lines.contains("  Short 1.0.0".padding(toLength: 32, withPad: " ", startingAt: 0) + "reason"))
        // 28 columns still fit on the row.
        #expect(lines.contains("  ExactlyTwentyEightCols 1.0.0  reason"))
    }

    // Short names keep the column as narrow as they need.
    @Test func shortNamesKeepANarrowColumn() {
        let text = MigrationRenderer().text(report([("A", .local)]))
        #expect(text.contains("\n  A 1.0.0  reason\n"))
    }

    @Test(arguments: [
        ([("A", MigrationStatus.ready), ("B", .ready), ("C", .ready)], "MyApp: all 3 pods can move to Swift Package Manager."),
        ([("A", MigrationStatus.ready)], "MyApp: its only pod can move to Swift Package Manager."),
        ([("A", MigrationStatus.unknown)], "MyApp: 0 of 1 pod can move to Swift Package Manager now."),
        ([("A", MigrationStatus.ready), ("B", .noSwiftPM)], "MyApp: 1 of 2 pods can move to Swift Package Manager now."),
        ([], "MyApp has no pods."),
    ])
    func summaries(items: [(String, MigrationStatus)], summary: String) {
        #expect(MigrationRenderer.summary(report(items)) == summary)
    }

    // US-05/AC5.
    @Test func onlyReadyPodsPrintTheSummaryAndTheirLines() {
        #expect(MigrationRenderer().text(report([("Alamofire", .ready), ("Kingfisher", .ready)])) == """
            MyApp: all 2 pods can move to Swift Package Manager.

            ✓ Ready (2)
              Alamofire 1.0.0   reason
              Kingfisher 1.0.0  reason
            """)
    }

    // US-05/AC3.
    @Test func markdownReport() throws {
        try expectSnapshot(MigrationRenderer.markdown(migrationReport()), named: "migrate-mixed.migrate.md")
    }

    @Test func markdownEscapesBars() {
        let report = MigrationReport(project: "MyApp", items: [
            MigrationItem(pod: "A", version: nil, status: .unknown, reason: "a | b", packageURL: nil, products: [],
                          nextStep: "Next."),
        ])
        #expect(MigrationRenderer.markdown(report).hasSuffix("| ? Unknown | `A` |  | a \\| b | Next. |"))
    }

    // US-05/AC4.
    @Test func jsonReport() throws {
        try expectSnapshot(MigrationRenderer.json(migrationReport()), named: "migrate-mixed.migrate.json")
    }

    @Test func jsonHasEveryKeyForEveryPod() throws {
        let data = Data(try MigrationRenderer.json(migrationReport()).utf8)
        let document = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(document["schemaVersion"] as? Int == 1)
        #expect(document["project"] as? String == "MyApp")
        #expect(document["summary"] as? [String: Int] == ["pods": 12, "ready": 9])
        let pods = try #require(document["pods"] as? [[String: Any]])
        #expect(pods.count == 12)
        for pod in pods {
            #expect(Set(pod.keys) == ["pod", "version", "status", "reason", "packageURL", "products", "nextStep"])
        }
        let myLib = try #require(pods.first { $0["pod"] as? String == "MyLib" })
        #expect(myLib["version"] is NSNull)
        #expect(myLib["packageURL"] is NSNull)
        #expect(myLib["status"] as? String == "local")
    }

    @Test func noPods() {
        #expect(MigrationRenderer().text(report([])) == "MyApp has no pods.")
    }
}
