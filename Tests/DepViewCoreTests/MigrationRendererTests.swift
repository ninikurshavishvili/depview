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

    // D-11: an address too long for the column stays whole, on a line that starts further left.
    @Test func longAddressesFitIn80Columns() {
        let url = "code.videolan.org/fkuehne/azure-activedirectory-library-for-objc"
        let item = MigrationItem(pod: "GoogleAPIClientForREST", version: "4.2.0", status: .unknown,
                                 reason: "\(url), several products", packageURL: nil, products: [],
                                 nextStep: "Look for a Package.swift in \(url).")
        #expect(MigrationRenderer().text(MigrationReport(project: "MyApp", items: [item])) == """
            MyApp: 0 of 1 pod can move to Swift Package Manager now.

            ? Unknown (1)
              GoogleAPIClientForREST 4.2.0
                           \(url),
                                            several products
                                            → Look for a Package.swift in
                           \(url).
            """)
    }

    // US-05/AC7: a long name gets a line of its own, so it doesn't push everyone's details right.
    @Test func longNamesGetALineOfTheirOwn() {
        let text = MigrationRenderer().text(report([("AlignedCollectionViewFlowLayout", .local), ("Short", .local),
                                                     ("ExactlyTwentyEightCols", .local)]))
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

    // US-05/AC8: three or more Unknown pods with the same reason and next step print as one block.
    @Test func repeatedUnknownPodsShareOneBlock() {
        let other = MigrationItem(pod: "Delta", version: "2.0.0", status: .unknown, reason: "other reason", packageURL: nil,
                                  products: [], nextStep: "Look elsewhere.")
        let same = ["Alpha", "Bravo", "Charlie"].map {
            MigrationItem(pod: $0, version: "1.0.0", status: .unknown, reason: "Not in depview's list", packageURL: nil,
                          products: [], nextStep: "Look for a Package.swift in its repository.")
        }
        let text = MigrationRenderer().text(MigrationReport(project: "MyApp", items: same + [other]))
        #expect(text == """
            MyApp: 0 of 4 pods can move to Swift Package Manager now.

            ? Unknown (4)
              Delta 2.0.0  other reason
                           → Look elsewhere.
              Alpha 1.0.0, Bravo 1.0.0, Charlie 1.0.0
                           Not in depview's list
                           → For each, look for a Package.swift in its repository.
            """)
    }

    // Names in a block don't widen the column the rows use.
    @Test func blockNamesDontWidenTheColumn() {
        let same = ["AVeryLongPodNameIndeed", "B", "C"].map {
            MigrationItem(pod: $0, version: "1.0.0", status: .unknown, reason: "reason", packageURL: nil,
                          products: [], nextStep: "Next step.")
        }
        let row = MigrationItem(pod: "A", version: "1.0.0", status: .local, reason: "../A", packageURL: nil,
                                products: [], nextStep: "Add a Package.swift to ../A.")
        let text = MigrationRenderer().text(MigrationReport(project: "MyApp", items: [row] + same))
        #expect(text.contains("\n  A 1.0.0  ../A\n"))
    }

    // Two are clearer as rows; other statuses always keep a row per pod.
    @Test func fewerThanThreeOrOtherStatusesKeepTheirRows() {
        let text = MigrationRenderer().text(report([("A", .unknown), ("B", .unknown), ("C", .local), ("D", .local), ("E", .local)]))
        for pod in ["A", "B", "C", "D", "E"] {
            #expect(text.contains("\n  \(pod) 1.0.0  reason\n"), "\(pod)")
        }
    }

    // A block's names wrap between pods, never inside a name and its version.
    @Test func blockNamesWrapBetweenPods() {
        let items = (1...12).map {
            MigrationItem(pod: "SomePod\($0)", version: "10.0.\($0)", status: .unknown, reason: "reason", packageURL: nil,
                          products: [], nextStep: "Next step.")
        }
        let lines = MigrationRenderer().text(MigrationReport(project: "MyApp", items: items)).components(separatedBy: "\n")
        let names = lines.filter { $0.hasPrefix("  SomePod") }
        #expect(names.count > 1)
        for line in names {
            #expect(line.count <= 80, "\(line)")
            #expect(line.dropFirst(2).split(separator: ",").allSatisfy { $0.trimmingCharacters(in: .whitespaces).contains(" 10.0.") }, "\(line)")
        }
        #expect(names.last?.hasSuffix("SomePod12 10.0.12") == true)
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

    /// `ready` pods that can move now, `blockers` that aren't Ready, and pods that wait for some of them.
    private func waitingReport(project: String = "MyApp", ready: Int, blockers: [String],
                               waiting: [(String, [String])]) -> MigrationReport {
        let free = (0..<ready).map { "Free\($0)" }
        var items = report(blockers.map { ($0, .noSwiftPM) } + waiting.map { ($0.0, .ready) } + free.map { ($0, .ready) }).items
        for (index, pod) in waiting.enumerated() { items[blockers.count + index].waitsFor = pod.1 }
        return MigrationReport(project: project, items: items)
    }

    // US-10/AC5: waiting pods aren't counted, and the summary says what they wait for.
    @Test func summariesWithWaitingPods() {
        #expect(MigrationRenderer.summary(waitingReport(ready: 10, blockers: ["OneDriveSDK", "B", "C", "D"], waiting: [("Base32", ["OneDriveSDK"])]))
                == "MyApp: 10 of 15 pods can move to Swift Package Manager now. 1 more waits for OneDriveSDK.")
        #expect(MigrationRenderer.summary(waitingReport(ready: 1, blockers: ["A"], waiting: [("B", ["A"]), ("C", ["A"])]))
                == "MyApp: 1 of 4 pods can move to Swift Package Manager now. 2 more wait for A.")
        #expect(MigrationRenderer.summary(waitingReport(ready: 0, blockers: ["A", "B"], waiting: [("C", ["A"]), ("D", ["B"])]))
                == "MyApp: 0 of 4 pods can move to Swift Package Manager now. 2 more wait for other pods.")
        #expect(MigrationRenderer.summary(waitingReport(ready: 0, blockers: ["A", "B"], waiting: [("C", ["A", "B"])]))
                == "MyApp: 0 of 3 pods can move to Swift Package Manager now. 1 more waits for other pods.")
    }

    // D-11: the text puts the second sentence on its own line when both don't fit in 80 columns.
    @Test func aLongSummaryTakesTwoLines() {
        let long = MigrationRenderer().text(waitingReport(project: "ProteGO-Safe", ready: 12, blockers: ["Firebase"], waiting: [("Core", ["Firebase"])]))
        #expect(long.hasPrefix("ProteGO-Safe: 12 of 14 pods can move to Swift Package Manager now.\n1 more waits for Firebase.\n\n"))
        let short = MigrationRenderer().text(waitingReport(project: "App", ready: 1, blockers: ["A"], waiting: [("B", ["A"])]))
        #expect(short.hasPrefix("App: 1 of 3 pods can move to Swift Package Manager now. 1 more waits for A.\n\n"))
    }

    // US-10/AC4: waiting pods have their own group before Ready. Four wait for the same pod, so
    // they share a block, like Unknown pods (US-05/AC8).
    @Test func textReportWithWaitingPods() throws {
        let text = MigrationRenderer().text(try migrationReport("migrate-waiting"))
        for line in text.split(separator: "\n") { #expect(line.count <= 80, "\(line)") }
        try expectSnapshot(text, named: "migrate-waiting.migrate.txt")
    }

    // With --verbose, each one says what to add later.
    @Test func verboseWaitingPodsKeepTheirRows() throws {
        let text = MigrationRenderer(verbose: true).text(try migrationReport("migrate-waiting"))
        #expect(!text.contains("each waits for"))
        #expect(text.contains("  Firebase 10.18.0             waits for LegacyAnalytics\n"
                              + "                               → Solve LegacyAnalytics first. Then add\n"))
    }

    @Test func twoPodsThatWaitForTheSamePodKeepTheirRows() {
        let text = MigrationRenderer().text(waitingReport(ready: 0, blockers: ["A"], waiting: [("B", ["A"]), ("C", ["A"])]))
        #expect(text.contains("» Waiting (2)\n  B 1.0.0  waits for A\n           → Next step.\n  C 1.0.0  waits for A\n"))
    }

    // D-04: a colour, with the symbol and the word.
    @Test func waitingIsYellow() throws {
        let text = MigrationRenderer(style: .ansi).text(try migrationReport("migrate-waiting"))
        #expect(text.contains("\u{1B}[33m» Waiting (5)\u{1B}[0m"))
    }

    @Test func markdownReportWithWaitingPods() throws {
        try expectSnapshot(MigrationRenderer.markdown(migrationReport("migrate-waiting")), named: "migrate-waiting.migrate.md")
    }

    // US-10/AC6: a waiting pod is still `ready`, and `waitsFor` says what holds it back.
    @Test func jsonReportWithWaitingPods() throws {
        let json = try MigrationRenderer.json(migrationReport("migrate-waiting"))
        try expectSnapshot(json, named: "migrate-waiting.migrate.json")
        let document = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let pods = try #require(document["pods"] as? [[String: Any]])
        let charts = try #require(pods.first { $0["pod"] as? String == "Charts" })
        #expect(charts["status"] as? String == "ready")
        #expect(charts["waitsFor"] as? [String] == ["LegacyKit"])
        let moya = try #require(pods.first { $0["pod"] as? String == "Moya" })
        #expect(moya["waitsFor"] as? [String] == [])
        // As in 1.4.0: every Ready pod, waiting or not.
        #expect(document["summary"] as? [String: Int] == ["pods": 9, "ready": 7])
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
            #expect(Set(pod.keys) == ["pod", "version", "status", "reason", "packageURL", "products", "nextStep", "waitsFor"])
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
