import Foundation
import Testing
@testable import DepViewCore

struct MigrationPlanTests {
    /// A plan for pods written as "A > B C": A depends on B and C. The Podfile lists `direct`,
    /// and there's a package for each pod in `mapped`, only after a major update for the ones in
    /// `partial`; the others are Unknown.
    private func plan(_ pods: [String], direct: [String], mapped: [String], partial: [String] = []) throws -> MigrationPlan {
        var lines = ["PODS:"]
        for pod in pods {
            let parts = pod.components(separatedBy: " > ")
            let children = parts.count > 1 ? parts[1].split(separator: " ") : []
            lines.append("  - \(parts[0]) (1.0.0)" + (children.isEmpty ? "" : ":"))
            lines += children.map { "    - \($0)" }
        }
        lines += ["", "DEPENDENCIES:"] + direct.map { "  - \($0)" } + ["", "COCOAPODS: 1.15.2", ""]
        let folder = try podsProject(lockFile: lines.joined(separator: "\n"))
        defer { removePodsProject(folder) }
        let table = MappingTable((mapped + partial).map {
            MappingEntry(pod: $0, packageURL: "https://github.com/acme/\($0)", products: [$0],
                         sourceLink: "https://github.com/acme/\($0)/blob/1.0.0/Package.swift",
                         minVersion: partial.contains($0) ? "2.0.0" : nil)
        })
        let graph = try PodsLoader(keepsSubspecs: true).load(from: folder)
        return MigrationPlan(MigrationAdvisor(mapping: table).advise(graph), graph: graph)
    }

    private func names(_ plan: MigrationPlan) -> [[String]] { plan.steps.map { $0.pods.map(\.pod) } }

    // US-11/AC1.
    @Test func podsThatShareADependencyMoveTogether() throws {
        let plan = try plan(["SignIn > Fetcher", "Storage > Fetcher", "Fetcher"], direct: ["Storage", "SignIn"],
                            mapped: ["SignIn", "Storage"])
        #expect(names(plan) == [["SignIn", "Storage"]])
        #expect(plan.steps.first?.shared == ["Fetcher"])
        #expect(plan.steps.first?.bringsAlong == ["Fetcher"])
        #expect(plan.blockers.isEmpty)
    }

    // US-11/AC1: what they share can be one of them, like RxSwift for RxCocoa.
    @Test func aPodMovesWithTheOneItUses() throws {
        let plan = try plan(["RxCocoa > RxSwift", "RxSwift"], direct: ["RxCocoa", "RxSwift"], mapped: ["RxCocoa", "RxSwift"])
        #expect(names(plan) == [["RxCocoa", "RxSwift"]])
        #expect(plan.steps.first?.shared == ["RxSwift"])
        #expect(plan.steps.first?.bringsAlong == [])
    }

    // US-11/AC1: A and C share nothing, but each shares something with B.
    @Test func sharingGoesThroughOtherPods() throws {
        let plan = try plan(["A > X", "B > X Y", "C > Y", "X", "Y"], direct: ["A", "C", "B"], mapped: ["A", "B", "C"])
        #expect(names(plan) == [["A", "B", "C"]])
        #expect(plan.steps.first?.shared == ["X", "Y"])
    }

    // US-11/AC2: the smallest first, counting what a pod brings along, then by name.
    @Test func separatePodsAreStepsWithTheSmallestFirst() throws {
        let plan = try plan(["Alpha > Helper", "Helper", "zeta", "Beta"], direct: ["Alpha", "zeta", "Beta"],
                            mapped: ["Alpha", "zeta", "Beta"])
        #expect(names(plan) == [["Beta"], ["zeta"], ["Alpha"]])
        #expect(plan.steps.map(\.size) == [1, 1, 2])
        #expect(plan.steps.allSatisfy { $0.shared.isEmpty })
    }

    // US-11/AC3: the one that holds back the most first, then by name.
    @Test func blockersThatHoldBackTheMostComeFirst() throws {
        let plan = try plan(["Zed > One Two", "Alpha", "Mid > Two", "beta", "One", "Two"],
                            direct: ["Zed", "Alpha", "Mid", "beta"], mapped: ["One", "Two"])
        #expect(plan.blockers.map(\.item.pod) == ["Zed", "Mid", "Alpha", "beta"])
        #expect(plan.blockers.map(\.holdsBack) == [2, 1, 0, 0])
    }

    // US-11/AC4: a pod that comes with another isn't a step or a blocker of its own.
    @Test func podsThatComeWithOthersArentSteps() throws {
        let plan = try plan(["Kit > Helper", "Helper > Deep", "Deep", "Old > Older", "Older"],
                            direct: ["Kit", "Old"], mapped: ["Kit"], partial: ["Old"])
        #expect(names(plan) == [["Kit"]])
        #expect(plan.steps.first?.bringsAlong == ["Deep", "Helper"])
        #expect(plan.blockers.map(\.item.pod) == ["Old"])
        #expect(plan.blockers.first?.bringsAlong == ["Older"])
    }

    // US-11/AC5.
    @Test func whenNothingCanMoveThereAreOnlyBlockers() throws {
        let plan = try plan(["Blocker > Base", "Base"], direct: ["Blocker"], mapped: ["Base"])
        #expect(plan.steps.isEmpty)
        #expect(plan.blockers.map(\.item.pod) == ["Blocker"])
        #expect(plan.blockers.first?.holdsBack == 1)
    }

    // Kit can move, but Shared stays for Blocker, so Kit's step says it could be there twice.
    @Test func aStepNamesWhatStaysInCocoaPods() throws {
        let plan = try plan(["Kit > Shared", "Blocker > Shared", "Shared"], direct: ["Kit", "Blocker"], mapped: ["Kit", "Shared"])
        #expect(names(plan) == [["Kit"]])
        #expect(plan.steps.first?.staysBehind == ["Shared"])
        #expect(plan.steps.first?.bringsAlong == [])
    }

    // MARK: Printed

    private func waitingPlan() throws -> (MigrationPlan, MigrationReport) {
        let folder = try podsProject("migrate-waiting")
        defer { removePodsProject(folder) }
        let graph = try PodsLoader(keepsSubspecs: true).load(from: folder)
        let report = MigrationAdvisor(mapping: .forTests).advise(graph)
        return (MigrationPlan(report, graph: graph), report)
    }

    // US-11/AC1, AC3: the steps, then "Then solve". D-11: 80 columns.
    @Test func textPlan() throws {
        let (plan, report) = try waitingPlan()
        let text = MigrationRenderer().text(plan, for: report)
        #expect(!text.contains("\u{1B}"))
        for line in text.split(separator: "\n") { #expect(line.count <= 80, "\(line)") }
        try expectSnapshot(text, named: "migrate-waiting.plan.txt")
    }

    // US-11/AC6: a checklist.
    @Test func markdownPlan() throws {
        let (plan, report) = try waitingPlan()
        try expectSnapshot(MigrationRenderer.markdown(plan, for: report), named: "migrate-waiting.plan.md")
    }

    /// A pod for plans written by hand.
    private func item(_ pod: String, _ status: MigrationStatus) -> MigrationItem {
        MigrationItem(pod: pod, version: "1.0.0", status: status, reason: "Reason", packageURL: nil, products: [],
                      nextStep: "Look for it.")
    }

    private let empty = DependencyGraph(rootID: "App", nodes: [:])

    // US-11/AC5: it says so, then the blockers. Three told the same thing share a block.
    @Test func textWhenNothingCanMove() {
        let report = MigrationReport(project: "MyApp", items: ["A", "B", "C"].map { item($0, .unknown) })
        let plan = MigrationPlan(report, graph: empty)
        #expect(MigrationRenderer().text(plan, for: report) == """
            MyApp: 0 of 3 pods can move to Swift Package Manager now.

            Nothing can move yet.

            Then solve (3)
              A 1.0.0, B 1.0.0, C 1.0.0
                each holds back no other pod
                ? Unknown: Reason
                → For each, look for it.
            """)
        #expect(MigrationRenderer.markdown(plan, for: report).contains("\n\nNothing can move yet.\n\n### Then solve\n\n- [ ] **A 1.0.0**"))
    }

    @Test func withoutBlockersThereAreOnlySteps() {
        let report = MigrationReport(project: "MyApp", items: [item("A", .ready)])
        #expect(MigrationRenderer().text(MigrationPlan(report, graph: empty), for: report) == """
            MyApp: its only pod can move to Swift Package Manager.

            ✓ Move now (1 step)
              1. A 1.0.0
                 → Look for it.
            """)
    }

    @Test func aPlanWithoutPods() {
        let report = MigrationReport(project: "MyApp", items: [])
        #expect(MigrationRenderer().text(MigrationPlan(report, graph: empty), for: report) == "MyApp has no pods.")
        #expect(MigrationRenderer.markdown(MigrationPlan(report, graph: empty), for: report) == "**MyApp has no pods.**")
    }

    @Test func whatStaysInCocoaPodsIsPrinted() throws {
        let kit = item("Kit", .ready)
        var shared = item("Shared", .ready)
        shared.waitsFor = ["Blocker"]
        let report = MigrationReport(project: "MyApp", items: [item("Blocker", .noSwiftPM), shared, kit])
        let graph = DependencyGraph(rootID: "App", nodes: [
            "App": DependencyNode(id: "App", name: "App", version: nil, url: nil, children: ["Kit", "Blocker"]),
            "Kit": DependencyNode(id: "Kit", name: "Kit", version: "1.0.0", url: nil, children: ["Shared"], source: .cocoapods),
            "Blocker": DependencyNode(id: "Blocker", name: "Blocker", version: "1.0.0", url: nil, children: ["Shared"], source: .cocoapods),
            "Shared": DependencyNode(id: "Shared", name: "Shared", version: "1.0.0", url: nil, children: [], source: .cocoapods),
        ])
        #expect(MigrationRenderer().text(MigrationPlan(report, graph: graph), for: report).contains(
            "  1. Kit 1.0.0\n     Check first: Shared stays in CocoaPods, so it could be in the app twice.\n"))
    }

    @Test func aPodCycleEnds() throws {
        let plan = try plan(["A > B", "B > C", "C > A"], direct: ["A"], mapped: ["A", "B", "C"])
        #expect(plan.steps.count == 1)
    }
}
