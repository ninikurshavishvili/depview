import Foundation
import Testing
@testable import DepViewCore

struct PageModelTests {
    // app → a → c → d, app → b → c, app → e
    private let diamond = PageModel(graph: makeGraph(root: "app", edges: [
        "app": ["e", "a", "b"], "a": ["c"], "b": ["c"], "c": ["d"], "d": [], "e": [],
    ]))

    /// The names behind a list of places in `packages`.
    private func names(_ places: [Int], in page: PageModel) -> [String] { places.map { page.packages[$0].name } }

    private func package(_ name: String, in page: PageModel) throws -> PageModel.Package {
        try #require(page.packages.first { $0.name == name })
    }

    /// The combined fixture: Xcode packages, local packages and pods.
    private func demo() throws -> (page: PageModel, graph: DependencyGraph, folder: String) {
        let demo = try DemoProject(workspace: true, pods: true)
        defer { demo.remove() }
        var loader = XcodeLoader()
        loader.derivedDataRoot = demo.derivedDataRoot
        loader.manifestReader = FakeManifests()
        let graph = try loader.loadWithWarnings(from: demo.project).graph
        return (PageModel(graph: graph), graph, demo.folder.path)
    }

    @Test func theProjectComesFirstThenPackagesByName() {
        #expect(diamond.packages.map(\.name) == ["app", "a", "b", "c", "d", "e"])
        #expect(diamond.packages[0].kind == .project)
        #expect(names(diamond.packages[0].uses, in: diamond) == ["a", "b", "e"])
    }

    // US-13/AC4: every path from the app.
    @Test func aboveHoldsEveryPackageOnAPath() throws {
        #expect(names(try package("d", in: diamond).above, in: diamond) == ["app", "a", "b", "c"])
        #expect(names(try package("e", in: diamond).above, in: diamond) == ["app"])
        #expect(diamond.packages[0].above.isEmpty)
    }

    // US-13/AC4: who uses it directly, in why's words.
    @Test func saysWhyInWhysWords() throws {
        #expect(try package("d", in: diamond).why == ["Only c uses it directly, so that's where to remove d."])
        #expect(try package("c", in: diamond).why == [])
        #expect(names(try package("c", in: diamond).usedBy, in: diamond) == ["a", "b"])
        #expect(try package("e", in: diamond).why == ["app uses it directly."])

        let chain = PageModel(graph: makeGraph(root: "app", edges: ["app": ["a"], "a": ["b"], "b": ["c"], "c": []]))
        #expect(try package("c", in: chain).why == ["Every path to it goes through a and b.",
                                                    "Only b uses it directly, so that's where to remove c."])
    }

    @Test func saysWhatWhyPrints() throws {
        let graph = try SPMLoader.parse(fixture("spm-medium"))
        let page = PageModel(graph: graph)
        for shown in page.packages.dropFirst() {
            let result = try WhyQuery().run(shown.name, in: graph)
            #expect(Set(names(shown.usedBy, in: page)) == Set(result.usedBy.map(\.name)))
            if shown.usedBy.count == 1 {
                #expect(WhyRenderer().render(result).contains(try #require(shown.why.last)), "\(shown.name)")
            }
        }
    }

    // US-14/AC1: the same count as tree's +N.
    @Test func whatGoesTooMatchesTheTree() throws {
        let graph = try SPMLoader.parse(fixture("spm-medium"))
        let page = PageModel(graph: graph)
        let dependencies = try package("swift-dependencies", in: page)
        #expect(names(dependencies.goesToo, in: page)
                == ["combine-schedulers", "swift-clocks", "swift-concurrency-extras", "swift-issue-reporting"])
        #expect(TreeRenderer().render(graph).contains("swift-dependencies 1.17.2  +\(dependencies.goesToo.count)\n"))
        #expect(dependencies.blockers.isEmpty)
        #expect(dependencies.removal == "Remove it from Medium, and 4 packages go away with it.")
        #expect(try package("e", in: diamond).removal == "Remove it from app, and only e goes away.")
    }

    // US-14/AC2
    @Test func saysWhoMustStopUsingItFirst() throws {
        let shared = try package("c", in: diamond)
        #expect(names(shared.blockers, in: diamond) == ["a", "b"])
        #expect(shared.removal == "After that, 1 package goes away with it.")

        // Direct, and used by another package too.
        let page = PageModel(graph: makeGraph(root: "app", edges: ["app": ["a", "b"], "a": ["b"], "b": []]))
        let both = try package("b", in: page)
        #expect(names(both.blockers, in: page) == ["app", "a"])
        #expect(both.removal == "After that, only b goes away.")
    }

    // US-14/AC3: the bars stats draws, without its limit of five.
    @Test func bringsInMatchesStats() throws {
        var edges: [String: [String]] = ["app": []]
        for heavy in 1...7 {
            edges["app"]?.append("h\(heavy)")
            edges["h\(heavy)"] = (0..<(heavy % 4)).map { "h\(heavy)-\($0)" }
            for light in edges["h\(heavy)"] ?? [] { edges[light] = [] }
        }
        let graph = makeGraph(root: "app", edges: edges)
        let page = PageModel(graph: graph)
        #expect(page.bringsIn.map { "\(page.packages[$0.package].name) \($0.count)" }
                == ["h3 3", "h7 3", "h2 2", "h6 2", "h1 1", "h5 1"])
        #expect(GraphStats(graph: graph).heaviest.map { "\($0.package) \($0.bringsIn)" }
                == page.bringsIn.prefix(5).map { "\(page.packages[$0.package].name) \($0.count)" })
    }

    // US-13/AC5
    @Test func moreThan60PackagesStartCollapsed() {
        func page(_ count: Int) -> PageModel {
            let names = (1...count).map { "p\($0)" }
            var edges = Dictionary(uniqueKeysWithValues: names.map { ($0, [String]()) })
            edges["app"] = names
            return PageModel(graph: makeGraph(root: "app", edges: edges))
        }
        #expect(!page(60).startsCollapsed)
        #expect(page(61).startsCollapsed)
    }

    // US-13/AC6, NFR-08
    @Test func leavesOutEveryPathFromThisMac() throws {
        let (page, graph, folder) = try demo()
        #expect(graph.nodes.values.contains { $0.isLocal && $0.id != graph.rootID })
        let json = String(decoding: try JSONEncoder.depview.encode(page), as: UTF8.self)
        #expect(!json.contains(folder))
        #expect(!json.contains(NSHomeDirectory()))
        #expect(!json.contains(FileManager.default.temporaryDirectory.path))
        let local = try #require(page.packages.first { $0.kind == .local })
        #expect(local.link == nil)
        #expect(local.detail.contains("local"))
    }

    @Test(arguments: [
        ("https://github.com/acme/Kit.git", "https://github.com/acme/Kit"),
        ("git@github.com:acme/Kit.git", "https://github.com/acme/Kit"),
        ("https://nini:secret@github.com/acme/Kit", "https://github.com/acme/Kit"),
        ("https://gitlab.com/acme/Kit", "https://gitlab.com/acme/Kit"),
        ("https://nini:secret@gitlab.com/acme/Kit", nil),
        ("https://gitlab.com/acme/Kit?private_token=secret", nil),
        ("git@git.acme.com:ios/Kit.git", nil),
        ("/Users/dev/Kit", nil), ("file:///Users/dev/Kit", nil), ("../Kit", nil),
        ("javascript:alert(1)", nil), (nil, nil),
    ] as [(String?, String?)])
    func linksOnlyToPublicPages(address: String?, link: String?) {
        #expect(PageModel.publicLink(address) == link)
    }

    @Test func detailsReadLikeTheTree() throws {
        let (page, graph, _) = try demo()
        #expect(TreeRenderer().render(graph).hasPrefix("\(page.project)  \(page.summary)\n"))
        for package in page.packages.dropFirst() where package.kind == .unreleased {
            #expect(package.detail.hasPrefix("branch ") || package.detail.hasPrefix("commit "))
        }
        #expect(page.packages.contains { $0.detail.hasSuffix(" · pod") })
    }

    // Every line goes right, and the deepest package is as deep as stats says.
    @Test func columnsFollowTheLongestChain() throws {
        let (page, graph, _) = try demo()
        for package in page.packages {
            for child in package.uses { #expect(page.packages[child].column > package.column) }
        }
        #expect(page.packages.map(\.column).max() == GraphStats(graph: graph).maxDepth)
        for (_, column) in Dictionary(grouping: page.packages, by: \.column) {
            #expect(column.map(\.row).sorted() == Array(0..<column.count))
        }
    }

    @Test func rowsKeepNeighboursTogether() throws {
        // x is under b and y under a: in name order, their lines would cross.
        let page = PageModel(graph: makeGraph(root: "app", edges: ["app": ["a", "b"], "a": ["y"], "b": ["x"], "x": [], "y": []]))
        let rows = Dictionary(uniqueKeysWithValues: page.packages.map { ($0.name, $0.row) })
        #expect((rows["a"] == 0) == (rows["y"] == 0))
    }

    @Test func aCycleEnds() throws {
        let page = PageModel(graph: makeGraph(root: "app", edges: ["app": ["a"], "a": ["b"], "b": ["a", "c"], "c": []]))
        #expect(names(try package("a", in: page).above, in: page) == ["app", "b"])
        // b goes away with a, so it isn't in the way.
        #expect(try package("a", in: page).blockers.isEmpty)
        #expect(try package("a", in: page).removal == "Remove it from app, and 2 packages go away with it.")
    }

    @Test func aProjectWithoutDependencies() {
        let page = PageModel(graph: makeGraph(root: "app", edges: ["app": []]))
        #expect(page.packages.count == 1)
        #expect(page.summary == "no dependencies")
        #expect(page.bringsIn.isEmpty)
    }

    // NFR-03: dictionaries have no order of their own.
    @Test func isTheSameEveryTime() throws {
        let edges = ["app": ["c", "a", "b"], "a": ["d", "e"], "b": ["e", "d"], "c": ["d"], "d": [], "e": []]
        let first = PageModel(graph: makeGraph(root: "app", edges: edges))
        for _ in 0..<20 { #expect(PageModel(graph: makeGraph(root: "app", edges: edges)) == first) }
    }

    // MARK: - Migration

    /// The page for a Podfile.lock with `MappingTable.forTests`, and the answers `known` has.
    private func pods(lockFile text: String, known: [String: PodFacts] = [:]) throws -> PageModel {
        let folder = try podsProject(lockFile: text)
        defer { removePodsProject(folder) }
        let checks = PodChecks(pods: try PodsLoader(keepsSubspecs: true).load(from: folder), mapping: .forTests) { asked in
            known.filter { name, _ in asked.contains { $0.name == name } }
        }
        return PageModel(graph: try PodsLoader().load(from: folder), checks: checks)
    }

    // US-14/AC4, D-17: the same statuses, numbers and words as migrate.
    @Test func migrationIsTheReportMigratePrints() throws {
        let migration = try #require(try pods(lockFile: try lockFile("migrate-mixed")).migration)
        let report = try migrationReport()
        #expect(migration.summary == MigrationRenderer.summary(report))
        #expect(migration.groups.map(\.label) == ["~ Partial", "⌂ Local", "? Unknown", "✓ Ready"])
        for group in migration.groups {
            let items = report.items.filter { $0.status == group.status }
            #expect(group.count == items.count)
            #expect(Set(group.advice.flatMap(\.pods).map(\.name)) == Set(items.map(\.pod)))
            for advice in group.advice where group.status != .unknown {
                let item = try #require(items.first { $0.pod == advice.pods[0].name })
                #expect(advice.reason == item.reason && advice.nextStep == item.nextStep)
            }
        }
    }

    // T-50, D-16: a pod that has to wait isn't in the Ready group, and says what it waits for.
    @Test func waitingPodsHaveTheirOwnGroup() throws {
        let migration = try #require(try pods(lockFile: try lockFile("migrate-waiting")).migration)
        let report = try migrationReport("migrate-waiting")
        #expect(migration.summary == "MyApp: 2 of 9 pods can move to Swift Package Manager now. 5 more wait for other pods.")
        #expect(migration.groups.map(\.label) == ["? Unknown", "» Waiting", "✓ Ready"])
        #expect(migration.groups.map(\.count) == [2, report.waiting.count, report.canMoveNowCount])
        #expect(migration.groups.map(\.isWaiting) == [false, true, false])

        let charts = try #require(migration.groups[1].advice.first { $0.pods[0].name == "Charts" })
        #expect(charts.reason == "waits for LegacyKit")
        #expect(charts.nextStep.hasPrefix("Solve LegacyKit first. Then add "))
        #expect(charts.link == "https://github.com/danielgindi/Charts")
    }

    @Test func podsLeadToTheirPlaceInTheGraph() throws {
        let page = try pods(lockFile: try lockFile("migrate-mixed"))
        for pod in try #require(page.migration).groups.flatMap(\.advice).flatMap(\.pods) {
            #expect(page.packages[try #require(pod.package)].name == pod.name)
        }
    }

    // US-14/AC4: what migrate hasn't looked up yet.
    @Test func podsNotCheckedYetSayRunMigrate() throws {
        let page = try pods(lockFile: try lockFile("migrate-mixed"))
        let unknown = try #require(page.migration?.groups.first { $0.status == .unknown })
        #expect(unknown.advice.map(\.pods[0].name) == ["LegacyKit"])
        #expect(unknown.advice[0].nextStep.hasPrefix("Run depview migrate"))
        #expect(page.migration?.hasUnchecked == true)
    }

    @Test func usesTheAnswersMigrateKept() throws {
        let facts = PodFacts(repositoryURL: "https://github.com/acme/LegacyKit", swiftPackage: PodFacts.SwiftPackage.none, lastPush: Date())
        let page = try pods(lockFile: try lockFile("migrate-mixed"), known: ["LegacyKit": facts])
        #expect(page.migration?.groups.first?.label == "✗ No SwiftPM")
        #expect(page.migration?.groups.first?.advice.first?.link == "https://github.com/acme/LegacyKit")
        #expect(page.migration?.hasUnchecked == false)
    }

    // migrate never looks these up, so "Run depview migrate" would lead nowhere.
    @Test func aPrivatePodDoesntSayRunMigrate() throws {
        let page = try pods(lockFile: """
            PODS:
              - Secret (1.0.0)

            DEPENDENCIES:
              - Secret

            SPEC REPOS:
              https://git.acme.com/specs.git:
                - Secret

            COCOAPODS: 1.15.2
            """)
        let advice = try #require(page.migration?.groups.first?.advice.first)
        #expect(advice.reason == "Not from CocoaPods' public specs, so not checked online")
        #expect(!advice.nextStep.contains("depview migrate"))
        #expect(page.migration?.hasUnchecked == false)
    }

    @Test func podsToldTheSameShareAnEntry() throws {
        let names = ["NewA", "NewB", "NewC"]
        let page = try pods(lockFile: "PODS:\n" + names.map { "  - \($0) (1.0.0)\n" }.joined()
                            + "\nDEPENDENCIES:\n" + names.map { "  - \($0)\n" }.joined() + "\nCOCOAPODS: 1.15.2\n")
        let group = try #require(page.migration?.groups.first)
        #expect(group.count == 3)
        #expect(group.advice.count == 1)
        #expect(group.advice.first?.pods.map(\.name) == names)
    }

    // US-13/AC6, NFR-08: "../MyLib" is in the Podfile; a path through the home folder isn't shown.
    @Test(arguments: [
        ("../MyLib", "../MyLib", "Add a Package.swift to ../MyLib."),
        ("/Users/nini/Work/MyLib", "MyLib, a folder on the Mac this page is from", "Add a Package.swift to MyLib."),
        ("../../../../../../../../../../../Users/nini/MyLib", "MyLib, a folder on the Mac this page is from", "Add a Package.swift to MyLib."),
    ])
    func aLocalPodsFolder(path: String, reason: String, nextStep: String) throws {
        let page = try pods(lockFile: """
            PODS:
              - MyLib (1.0.0)

            DEPENDENCIES:
              - MyLib (from `\(path)`)

            EXTERNAL SOURCES:
              MyLib:
                :path: "\(path)"

            COCOAPODS: 1.15.2
            """)
        let advice = try #require(page.migration?.groups.first?.advice.first)
        #expect(advice.reason == reason)
        #expect(advice.nextStep == nextStep)
        #expect(!String(decoding: try JSONEncoder.depview.encode(page), as: UTF8.self).contains("nini"))
    }

    // US-14/AC5
    @Test func noMigrationWithoutPods() throws {
        #expect(diamond.migration == nil)
        #expect(!(try HTMLRenderer.data(diamond)).contains("migration"))
    }
}
