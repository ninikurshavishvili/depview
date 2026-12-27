import Foundation
import Testing
@testable import DepViewCore

struct SPMLoaderTests {
    @Test func parsesTinyPackage() throws {
        let graph = try SPMLoader.parse(fixture("spm-tiny"))
        #expect(graph.rootID == "depview")
        #expect(graph.nodes.count == 2)

        let root = try #require(graph.nodes["depview"])
        #expect(root.version == nil)
        #expect(root.children == ["swift-argument-parser"])

        let parser = try #require(graph.nodes["swift-argument-parser"])
        #expect(parser.version == "1.8.2")
        #expect(parser.url == "https://github.com/apple/swift-argument-parser")
        #expect(parser.children.isEmpty)
        #expect(parser.source == .spm)
    }

    @Test func sharedDependencyBecomesOneNode() throws {
        let graph = try SPMLoader.parse(fixture("spm-shared"))
        #expect(graph.nodes.count == 4)
        #expect(graph.nodes["app"]?.children == ["networking", "analytics"])
        #expect(graph.nodes["networking"]?.children == ["logging"])
        #expect(graph.nodes["analytics"]?.children == ["logging"])
    }

    @Test func parsesMediumPackage() throws {
        let graph = try SPMLoader.parse(fixture("spm-medium"))
        #expect(graph.rootID == "medium")
        // The JSON has 10 entries, because shared packages repeat under each parent.
        #expect(graph.nodes.count == 6)

        let dependencies = try #require(graph.nodes["swift-dependencies"])
        #expect(dependencies.version == "1.17.2")
        #expect(dependencies.url == "https://github.com/pointfreeco/swift-dependencies")
        #expect(dependencies.children == [
            "combine-schedulers", "swift-clocks", "swift-concurrency-extras", "swift-issue-reporting",
        ])

        #expect(graph.nodes["swift-clocks"]?.version == "1.1.1")
        #expect(graph.nodes["combine-schedulers"]?.url == "https://github.com/pointfreeco/combine-schedulers")
    }

    // Each of these is listed three times in the JSON, once under each package
    // that uses it, but becomes one node with all three as parents.
    @Test(arguments: ["swift-concurrency-extras", "swift-issue-reporting"])
    func mediumSharedPackageIsOneNode(_ id: String) throws {
        let graph = try SPMLoader.parse(fixture("spm-medium"))
        let parents = graph.nodes.values.filter { $0.children.contains(id) }.map(\.id)
        #expect(parents.sorted() == ["combine-schedulers", "swift-clocks", "swift-dependencies"])
        #expect(graph.nodes[id]?.children == [])
    }

    // SwiftPM prints "unspecified" for a branch or a commit; Package.resolved says which.
    @Test func pinsComeFromPackageResolved() throws {
        let output = Data("""
            {"identity": "app", "name": "App", "url": "/Users/dev/Projects/App", "version": "unspecified",
             "dependencies": [
               {"identity": "kit", "name": "Kit", "url": "https://github.com/dev/kit", "version": "unspecified", "dependencies": []},
               {"identity": "net", "name": "Net", "url": "https://github.com/dev/net", "version": "2.0.0", "dependencies": []}
             ]}
            """.utf8)
        let pins = [PackagePin(identity: "kit", location: "https://github.com/dev/kit", version: "main", pin: .branch)]
        let graph = try SPMLoader.parse(output, pins: pins)
        #expect(graph.nodes["kit"]?.version == "main")
        #expect(graph.nodes["kit"]?.pin == .branch)
        #expect(graph.nodes["net"]?.pin == .release)
        #expect(graph.nodes["app"]?.pin == nil)
    }

    @Test func readsEachPackagesLicenseFile() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("MIT License".utf8).write(to: folder.appendingPathComponent("LICENSE"))
        let output = Data("""
            {"identity": "app", "name": "App", "url": "/Users/dev/Projects/App", "version": "unspecified",
             "path": "\(folder.path)",
             "dependencies": [{"identity": "kit", "name": "Kit", "url": "https://github.com/dev/kit", "version": "1.0.0",
                               "path": "\(folder.path)", "dependencies": []}]}
            """.utf8)
        let graph = try SPMLoader.parse(output, readsLicenses: true)
        #expect(graph.nodes["kit"]?.license == "MIT")
        // The project's own license isn't one of its dependencies'.
        #expect(graph.nodes["app"]?.license == nil)
    }

    @Test func skipsProgressLinesBeforeJSON() throws {
        let output = Data("Fetching https://github.com/apple/swift-argument-parser\n".utf8) + (try fixture("spm-tiny"))
        #expect(try SPMLoader.parse(output).nodes.count == 2)
    }

    @Test(arguments: ["", "not json", #"{"identity": "broken"}"#])
    func rejectsUnreadableOutput(_ output: String) {
        #expect(throws: DepViewError.unreadableOutput) {
            try SPMLoader.parse(Data(output.utf8))
        }
    }

    @Test func missingFolder() {
        let folder = URL(fileURLWithPath: "/no/such/folder")
        #expect(throws: DepViewError.folderNotFound(path: folder.path)) {
            try SPMLoader().load(from: folder)
        }
    }

    @Test func folderWithoutManifest() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        #expect(throws: DepViewError.noPackageManifest(path: folder.path)) {
            try SPMLoader().load(from: folder)
        }
    }

    // The script waits for a file that only appears once its first line has been reported.
    @Test func reportsLinesWhileTheCommandRuns() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let script = """
            echo "Fetching kit" >&2
            for i in $(seq 200); do [ -f seen ] && break; sleep 0.05; done
            [ -f seen ] && echo "in time" || echo "too late"
            """
        let lines = Locked<[String]>([])
        let output = try SwiftCLI.run(command: ["sh", "-c", script], in: folder) { line in
            lines.withLock { $0.append(line) }
            if line == "Fetching kit" {
                FileManager.default.createFile(atPath: folder.appendingPathComponent("seen").path, contents: nil)
            }
        }
        #expect(String(decoding: output, as: UTF8.self) == "in time\n")
        #expect(lines.withLock { $0 } == ["Fetching kit", "in time"])
    }

    // A pipe holds 64 KB, so a reader that finishes one before the other would wait forever.
    @Test(.timeLimit(.minutes(1))) func readsTwoFullPipesAtOnce() throws {
        let script = """
            head -c 300000 /dev/zero | tr '\\0' e >&2
            head -c 300000 /dev/zero | tr '\\0' o
            head -c 300000 /dev/zero | tr '\\0' e >&2
            """
        let output = try SwiftCLI.run(command: ["sh", "-c", script], in: FileManager.default.temporaryDirectory) { _ in }
        #expect(output == Data(repeating: UInt8(ascii: "o"), count: 300_000))
    }

    @Test func failedCommandsAreErrors() {
        let folder = FileManager.default.temporaryDirectory
        #expect(throws: DepViewError.swiftCommandFailed(output: "error: no such package")) {
            try SwiftCLI.run(command: ["sh", "-c", "echo 'error: no such package' >&2; exit 1"], in: folder) { _ in }
        }
        #expect(throws: DepViewError.swiftNotFound) {
            try SwiftCLI.run(command: ["depview-no-such-command"], in: folder) { _ in }
        }
    }
}

/// An App package that uses Kit, a git repository in the folder next to it with releases 1.0.0
/// and 1.1.0 and a main branch. SwiftPM treats Kit like any package it downloads, without the network.
private struct AppAndKit {
    let folder: URL
    var app: URL { folder.appendingPathComponent("App") }
    var kit: URL { folder.appendingPathComponent("Kit") }
    var resolvedFile: URL { app.appendingPathComponent("Package.resolved") }
    var loader: SPMLoader {
        var loader = SPMLoader()
        loader.cache = folder.appendingPathComponent("cache")
        return loader
    }

    init(requirement: String = #"from: "1.0.0""#) throws {
        folder = try temporaryFolder().resolvingSymlinksInPath()
        try write("// Kit", to: "Kit/Sources/Kit/Kit.swift")
        try write("""
            // swift-tools-version: 6.0
            import PackageDescription
            let package = Package(name: "Kit", products: [.library(name: "Kit", targets: ["Kit"])], targets: [.target(name: "Kit")])
            """, to: "Kit/Package.swift")
        try git("init", "--quiet", "--initial-branch=main")
        for version in ["1.0.0", "1.1.0"] {
            try git("add", ".")
            try git("commit", "--quiet", "--allow-empty", "--message", version)
            try git("tag", version)
        }
        try write("// App", to: "App/Sources/App/App.swift")
        try require(requirement)
    }

    /// Sets which version of Kit the app asks for.
    func require(_ requirement: String) throws {
        try write("""
            // swift-tools-version: 6.0
            import PackageDescription
            let package = Package(
                name: "App", dependencies: [.package(url: "\(kit.path)", \(requirement))],
                targets: [.target(name: "App", dependencies: [.product(name: "Kit", package: "Kit")])])
            """, to: "App/Package.swift")
    }

    /// Everything directly in the app's folder, hidden files too.
    func appContents() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: app.path).sorted()
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }

    private func write(_ text: String, to path: String) throws {
        let file = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func git(_ arguments: String...) throws {
        let settings = ["-c", "user.name=Test", "-c", "user.email=test@example.com",
                        "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false"]
        _ = try SwiftCLI.run(command: ["git"] + settings + arguments, in: kit) { _ in }
    }
}

/// These run the real `swift package`, on packages in a temporary folder.
struct SPMLoaderFilesTests {
    @Test func leavesNoFilesInThePackage() throws {
        let packages = try AppAndKit()
        defer { packages.remove() }
        let before = try packages.appContents()
        let graph = try packages.loader.load(from: packages.app)
        #expect(graph.nodes["kit"]?.version == "1.1.0")
        #expect(try packages.appContents() == before)

        // The second run uses the first one's copy: Kit can't be fetched any more.
        try FileManager.default.removeItem(at: packages.kit)
        let again = try packages.loader.load(from: packages.app)
        #expect(again.nodes["kit"]?.version == "1.1.0")
        #expect(try packages.appContents() == before)
    }

    // SwiftPM writes the branch to Package.resolved, so depview reads it before putting things back.
    @Test func branchesShowWithoutAPackageResolved() throws {
        let packages = try AppAndKit(requirement: #"branch: "main""#)
        defer { packages.remove() }
        let graph = try packages.loader.load(from: packages.app)
        #expect(graph.nodes["kit"]?.version == "main")
        #expect(graph.nodes["kit"]?.pin == .branch)
        #expect(!FileManager.default.fileExists(atPath: packages.resolvedFile.path))
    }

    @Test func putsBackAPackageResolvedThatSwiftChanged() throws {
        let packages = try AppAndKit(requirement: #"exact: "1.0.0""#)
        defer { packages.remove() }
        _ = try SwiftCLI.run(["package", "resolve"], in: packages.app)
        try FileManager.default.removeItem(at: packages.app.appendingPathComponent(".build"))
        let before = try Data(contentsOf: packages.resolvedFile)

        // It pins 1.0.0, so SwiftPM has to write a new one.
        try packages.require(#"exact: "1.1.0""#)
        let graph = try packages.loader.load(from: packages.app)
        #expect(graph.nodes["kit"]?.version == "1.1.0")
        #expect(try Data(contentsOf: packages.resolvedFile) == before)
    }

    @Test func usesTheBuildFolderThatIsThere() throws {
        let packages = try AppAndKit()
        defer { packages.remove() }
        _ = try SwiftCLI.run(["package", "resolve"], in: packages.app)
        let before = try Data(contentsOf: packages.resolvedFile)
        // Everything is in .build already, so it works without Kit.
        try FileManager.default.removeItem(at: packages.kit)
        let graph = try packages.loader.load(from: packages.app)
        #expect(graph.nodes["kit"]?.version == "1.1.0")
        #expect(try Data(contentsOf: packages.resolvedFile) == before)
    }

    @Test(arguments: [nil, "the project's own"]) func putsTheFileBackAfterAnError(original: String?) throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Package.resolved")
        if let original { try Data(original.utf8).write(to: file) }
        #expect(throws: DepViewError.unreadableOutput) {
            try SPMLoader.leavingAlone(file) { file in
                try Data("changed".utf8).write(to: file)
                throw DepViewError.unreadableOutput
            }
        }
        #expect((try? Data(contentsOf: file)) == original.map { Data($0.utf8) })
    }
}
