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
        #expect(try package("c", in: diamond).why == ["Used directly by a and b."])
        #expect(try package("e", in: diamond).why == ["app uses it directly."])

        let chain = PageModel(graph: makeGraph(root: "app", edges: ["app": ["a"], "a": ["b"], "b": ["c"], "c": []]))
        #expect(try package("c", in: chain).why == ["Every path to it goes through a and b.",
                                                    "Only b uses it directly, so that's where to remove c."])
    }

    @Test func theUsageSentenceIsTheOneWhyPrints() throws {
        let graph = try SPMLoader.parse(fixture("spm-medium"))
        let page = PageModel(graph: graph)
        for shown in page.packages.dropFirst() {
            let printed = WhyRenderer().render(try WhyQuery().run(shown.name, in: graph))
            #expect(printed.contains(try #require(shown.why.last)), "\(shown.name)")
        }
    }

    @Test func aLongListOfUsersIsCut() throws {
        var edges = ["app": (1...8).map { "u\($0)" }, "x": []]
        for user in 1...8 { edges["u\(user)"] = ["x"] }
        let page = PageModel(graph: makeGraph(root: "app", edges: edges))
        #expect(try package("x", in: page).why == ["Used directly by u1, u2, u3, u4, u5 and 3 more."])
        #expect(try package("x", in: page).usedBy.count == 8)
        #expect(try package("x", in: page).removal.first == "u1, u2, u3, u4, u5 and 3 more must stop using it first.")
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
        #expect(dependencies.removal == ["Remove it from Medium, and 4 packages go away with it."])
        #expect(try package("e", in: diamond).removal == ["Remove it from app, and only e goes away."])
    }

    // US-14/AC2
    @Test func saysWhoMustStopUsingItFirst() throws {
        let shared = try package("c", in: diamond)
        #expect(names(shared.blockers, in: diamond) == ["a", "b"])
        #expect(shared.removal == ["a and b must stop using it first.", "Then 1 package goes away with it."])

        // Direct, and used by another package too.
        let page = PageModel(graph: makeGraph(root: "app", edges: ["app": ["a", "b"], "a": ["b"], "b": []]))
        let both = try package("b", in: page)
        #expect(names(both.blockers, in: page) == ["a"])
        #expect(both.removal == ["app and a must stop using it first.", "Then only b goes away."])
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
        #expect(try package("a", in: page).removal == ["Remove it from app, and 2 packages go away with it."])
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
}
