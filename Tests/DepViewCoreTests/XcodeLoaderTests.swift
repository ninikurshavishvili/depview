import Foundation
import Testing
@testable import DepViewCore

/// FakeManifests that calls `onRead` for each manifest, to move a test's clock.
private struct SlowManifests: ManifestReader {
    let onRead: @Sendable () -> Void

    func manifest(ofPackageAt folder: URL) throws -> Manifest {
        onRead()
        return try FakeManifests().manifest(ofPackageAt: folder)
    }
}

struct XcodeLoaderTests {
    private func makeLoader(_ demo: DemoProject, manifests: FakeManifests = FakeManifests()) -> XcodeLoader {
        var loader = XcodeLoader()
        loader.derivedDataRoot = demo.derivedDataRoot
        loader.manifestReader = manifests
        return loader
    }

    @Test func resolvedProjectShowsTheWholeTree() throws {
        let demo = try DemoProject()
        defer { demo.remove() }
        let (graph, warnings) = try makeLoader(demo).loadWithWarnings(from: demo.project)
        #expect(warnings.isEmpty)
        try expectSnapshot(TreeRenderer().render(graph), named: "xcode-demo.tree.txt")
    }

    // Nothing gets downloaded for an Xcode project, so the line says "reading".
    @Test func saysItsReadingManifestsWhenThatIsSlow() throws {
        let demo = try DemoProject()
        defer { demo.remove() }
        let time = Locked<TimeInterval>(0)
        let printed = Locked<[String]>([])
        let progress = LoadProgress(style: .plain, clock: { time.withLock { $0 } },
                                    write: { text in printed.withLock { $0.append(text) } })
        var loader = makeLoader(demo)
        loader.manifestReader = SlowManifests { time.withLock { $0 += 1 }; progress.update() }
        loader.progress = progress
        let graph = try loader.load(from: demo.project)
        #expect(graph.nodes.count == 9)
        #expect(printed.withLock { $0 } == ["Swift is reading the packages Demo uses.\n"])
    }

    @Test func leavesOutPackagesXcodeNeverDownloaded() throws {
        let demo = try DemoProject()
        defer { demo.remove() }
        let graph = try makeLoader(demo).load(from: demo.project)
        #expect(Set(graph.nodes.keys) == [
            "demo.xcodeproj", "swift-dependencies", "combine-schedulers", "swift-clocks",
            "swift-concurrency-extras", "swift-issue-reporting", "feature", "settings", "logging",
        ])
    }

    // Logging is a package folder in the project, but only Settings uses it.
    @Test func packageFolderNoTargetLinksIsntADirectDependency() throws {
        let demo = try DemoProject()
        defer { demo.remove() }
        let graph = try makeLoader(demo).load(from: demo.project)
        #expect(graph.nodes[graph.rootID]?.children == ["swift-dependencies", "feature", "settings"])
        #expect(graph.nodes["settings"]?.children == ["feature", "logging"])
    }

    @Test func leavesOutPackagesTheAppDoesntReach() throws {
        let demo = try DemoProject()
        defer { demo.remove() }
        var manifests = FakeManifests()
        manifests.byFolder["Settings"] = .fake("Settings", uses: ["feature"])
        let graph = try makeLoader(demo, manifests: manifests).load(from: demo.project)
        #expect(graph.nodes["logging"] == nil)
        #expect(throws: DepViewError.self) {
            try WhyQuery().run("Logging", in: graph)
        }
    }

    @Test func versionsAndURLsComeFromPackageResolved() throws {
        let demo = try DemoProject()
        defer { demo.remove() }
        let graph = try makeLoader(demo).load(from: demo.project)
        #expect(graph.nodes["swift-clocks"]?.version == "1.1.1")
        #expect(graph.nodes["swift-clocks"]?.url == "https://github.com/pointfreeco/swift-clocks")
        #expect(graph.nodes["swift-clocks"]?.pin == .release)
        #expect(graph.nodes["feature"]?.version == nil)
        #expect(graph.nodes["feature"]?.pin == nil)
        #expect(graph.nodes["feature"]?.name == "Feature")
    }

    // Local packages are on disk already, so the links between them still show.
    @Test func unresolvedProjectShowsDirectDependencies() throws {
        let demo = try DemoProject(resolved: false)
        defer { demo.remove() }
        let (graph, warnings) = try makeLoader(demo).loadWithWarnings(from: demo.project)
        #expect(TreeRenderer(showSummary: false).render(graph) == """
            Demo
            ├── swift-dependencies 1.17.2
            ├── Feature
            │   └── ↑ swift-dependencies
            └── Settings  +1
                ├── Logging
                └── ↑ Feature
            """)
        #expect(warnings.count == 1)
        #expect(warnings.first?.contains("Xcode hasn't downloaded Demo's packages yet") == true)
    }

    @Test func derivedDataFolderCanBeGiven() throws {
        let demo = try DemoProject()
        defer { demo.remove() }
        var loader = makeLoader(demo)
        loader.derivedDataRoot = demo.folder.appendingPathComponent("nowhere")
        loader.derivedData = demo.derivedData
        #expect(try loader.load(from: demo.project).nodes.count == 9)
    }

    @Test func givenFolderWithoutPackagesThrows() throws {
        let demo = try DemoProject()
        defer { demo.remove() }
        var loader = makeLoader(demo)
        loader.derivedData = demo.folder
        #expect(throws: DepViewError.derivedDataNotFound(path: demo.folder.path)) {
            try loader.load(from: demo.project)
        }
    }

    @Test func unreadableManifestIsAWarning() throws {
        let demo = try DemoProject()
        defer { demo.remove() }
        var manifests = FakeManifests()
        manifests.byFolder["swift-clocks"] = nil
        let (graph, warnings) = try makeLoader(demo, manifests: manifests).loadWithWarnings(from: demo.project)
        #expect(warnings == ["Couldn't read swift-clocks's Package.swift, so its dependencies aren't shown."])
        #expect(graph.nodes["swift-clocks"]?.children == [])
    }

    // The workspace's own Tools package comes after the project's packages.
    @Test func cocoaPodsWorkspaceShowsItsPackages() throws {
        let demo = try DemoProject(workspace: true)
        defer { demo.remove() }
        let (graph, warnings) = try makeLoader(demo).loadWithWarnings(from: demo.project)
        #expect(graph.rootID == "demo.xcworkspace")
        #expect(graph.nodes[graph.rootID]?.children == ["swift-dependencies", "feature", "settings", "tools"])
        #expect(graph.nodes.count == 10)
        #expect(graph.nodes["swift-dependencies"]?.version == "1.17.2")
        #expect(warnings == ["This workspace uses CocoaPods, but there's no Podfile.lock next to it, "
                             + "so pods aren't shown. Run pod install, then try again."])
    }

    @Test func podsJoinTheWorkspacesPackages() throws {
        let demo = try DemoProject(workspace: true, pods: true)
        defer { demo.remove() }
        let (graph, warnings) = try makeLoader(demo).loadWithWarnings(from: demo.project)
        #expect(warnings.isEmpty)
        #expect(graph.nodes[graph.rootID]?.children == [
            "swift-dependencies", "feature", "settings", "tools", "Alamofire", "GoogleUtilities", "Kingfisher",
        ])
        #expect(graph.nodes.count == 14)  // the 10 without pods, and 4 pods
        #expect(graph.nodes["Alamofire"]?.isPod == true)
        #expect(graph.nodes["swift-dependencies"]?.isPod == false)
        #expect(graph.nodes["GoogleUtilities"]?.children == ["PromisesObjC"])
        try expectSnapshot(TreeRenderer().render(graph), named: "xcode-demo-pods.tree.txt")
    }

    @Test func podsKeepTheirSubspecsWhenAsked() throws {
        let demo = try DemoProject(workspace: true, pods: true)
        defer { demo.remove() }
        var loader = makeLoader(demo)
        loader.keepsSubspecs = true
        let graph = try loader.load(from: demo.project)
        #expect(graph.nodes["GoogleUtilities/Logger"]?.children == ["GoogleUtilities/Environment"])
        #expect(graph.nodes["GoogleUtilities"] == nil)
    }

    // The packages Xcode hasn't downloaded still get their warning; the pods show anyway.
    @Test func podsShowWhenPackagesArentResolved() throws {
        let demo = try DemoProject(resolved: false, workspace: true, pods: true)
        defer { demo.remove() }
        let (graph, warnings) = try makeLoader(demo).loadWithWarnings(from: demo.project)
        #expect(graph.nodes["Kingfisher"]?.version == "7.10.2")
        #expect(warnings.count == 1)
        #expect(warnings.first?.contains("Xcode hasn't downloaded Demo's packages yet") == true)
    }

    @Test func aPodWithAPackagesIDGetsItsOwn() {
        var nodes = ["app.xcodeproj": DependencyNode(id: "app.xcodeproj", name: "App", version: nil, url: nil,
                                                     children: ["nanopb"]),
                     "nanopb": DependencyNode(id: "nanopb", name: "nanopb", version: "2.30910.0", url: nil, children: [])]
        let pods = DependencyGraph(rootID: "podfile.lock", nodes: [
            "podfile.lock": DependencyNode(id: "podfile.lock", name: "App", version: nil, url: nil,
                                           children: ["FirebaseCore", "nanopb"]),
            "FirebaseCore": DependencyNode(id: "FirebaseCore", name: "FirebaseCore", version: "10.18.0", url: nil,
                                           children: ["nanopb"], source: .cocoapods),
            "nanopb": DependencyNode(id: "nanopb", name: "nanopb", version: "2.30909.1", url: nil, children: [],
                                     source: .cocoapods),
        ])
        let direct = XcodeLoader.merge(pods, into: &nodes)
        #expect(direct == ["FirebaseCore", "pod:nanopb"])
        #expect(nodes["FirebaseCore"]?.children == ["pod:nanopb"])
        #expect(nodes["pod:nanopb"]?.name == "nanopb")
        #expect(nodes["pod:nanopb"]?.version == "2.30909.1")
        #expect(nodes["nanopb"]?.version == "2.30910.0")
        #expect(nodes["podfile.lock"] == nil)
    }
}
