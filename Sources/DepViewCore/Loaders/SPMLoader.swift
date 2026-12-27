import Foundation

/// Loads a Swift package's resolved dependencies with `swift package show-dependencies`.
public struct SPMLoader: GraphLoader {
    /// Told what `swift` does while it runs. nil keeps quiet.
    public var progress: LoadProgress?
    /// Where packages without a .build folder get one. Tests set it.
    var cache = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/depview/packages")

    public init(progress: LoadProgress? = nil) {
        self.progress = progress
    }

    public func load(from folder: URL) throws -> DependencyGraph {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw DepViewError.folderNotFound(path: folder.path)
        }
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("Package.swift").path) else {
            throw DepViewError.noPackageManifest(path: folder.path)
        }
        let place = cacheFolder(for: folder)
        var arguments = ["package"]
        if !FileManager.default.fileExists(atPath: folder.appendingPathComponent(".build").path) {
            arguments += ["--scratch-path", place.appendingPathComponent("build").path]
        }
        arguments += ["show-dependencies", "--format", "json"]

        return try progress.during(.downloading(project: folder.standardizedFileURL.lastPathComponent)) {
            // Two depviews at once would take each other's Package.resolved for the project's own.
            let turn = FolderLock(in: place)
            defer { turn?.unlock() }
            return try Self.leavingAlone(folder.appendingPathComponent("Package.resolved")) { resolvedFile in
                let output = try SwiftCLI.run(arguments, in: folder) { [progress] in progress?.swiftPrinted($0) }
                // SwiftPM calls a branch or commit "unspecified"; Package.resolved says which it is.
                let pins = (try? Data(contentsOf: resolvedFile)).flatMap(PackageResolved.pins(from:)) ?? []
                return try Self.parse(output, pins: pins, readsLicenses: true)
            }
        }
    }

    /// The package's own folder in the cache, like "MyApp-<hash of its path>", the way Xcode
    /// names folders in DerivedData. In the temporary directory if the cache can't be written to.
    private func cacheFolder(for package: URL) -> URL {
        let package = package.resolvingSymlinksInPath().standardizedFileURL
        let name = "\(package.lastPathComponent)-\(DerivedData.folderHash(for: package.path))"
        let folder = cache.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard !FileManager.default.isWritableFile(atPath: folder.path) else { return folder }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("depview/\(name)")
        try? FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        return temporary
    }

    /// Runs `body`, which may create or change `file`, and then puts the file back as it was, also
    /// when `body` fails or depview is stopped. SwiftPM has no option to not write Package.resolved.
    static func leavingAlone<Result>(_ file: URL, _ body: (URL) throws -> Result) throws -> Result {
        let before = try? Data(contentsOf: file)
        // A file that's there but can't be read can't be put back, so it isn't touched.
        guard before != nil || !FileManager.default.fileExists(atPath: file.path) else { return try body(file) }
        let putBack: @Sendable () -> Void = {
            guard (try? Data(contentsOf: file)) != before else { return }
            if let before {
                try? before.write(to: file, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: file)
            }
        }
        let interruption = Interruption.shared.add(putBack, after: {})
        defer {
            putBack()
            Interruption.shared.remove(interruption)
        }
        return try body(file)
    }

    /// Builds a graph from the JSON that `show-dependencies --format json` prints. With
    /// `readsLicenses`, each package's license comes from the license file in its folder.
    static func parse(_ output: Data, pins: [PackagePin] = [], readsLicenses: Bool = false) throws -> DependencyGraph {
        // SwiftPM may print "Fetching..." lines before the JSON: skip to the first "{".
        guard let start = output.firstIndex(of: UInt8(ascii: "{")),
              let root = try? JSONDecoder().decode(SPMNode.self, from: Data(output[start...])) else {
            throw DepViewError.unreadableOutput
        }
        let pinned = Dictionary(pins.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        var nodes: [String: DependencyNode] = [:]

        func visit(_ node: SPMNode) {
            guard nodes[node.identity] == nil else { return }
            let isSpecified = node.version != "unspecified"
            nodes[node.identity] = DependencyNode(
                id: node.identity,
                name: node.name,
                version: isSpecified ? node.version : pinned[node.identity]?.version,
                url: node.url,
                children: node.dependencies.map(\.identity),
                pin: isSpecified ? .release : pinned[node.identity]?.pin,
                license: readsLicenses && node.identity != root.identity
                    ? node.path.flatMap { LicenseFile.license(inPackageAt: URL(fileURLWithPath: $0)) } : nil
            )
            node.dependencies.forEach(visit)
        }

        visit(root)
        return DependencyGraph(rootID: root.identity, nodes: nodes)
    }
}

private struct SPMNode: Decodable {
    let identity: String
    let name: String
    let url: String
    let version: String
    let path: String?
    let dependencies: [SPMNode]
}

/// Lets one depview at a time work on a package. A second one waits until the first is done.
private struct FolderLock {
    private let file: Int32

    /// nil if the folder can't be written to; then depview works without it.
    init?(in folder: URL) {
        file = open(folder.appendingPathComponent("lock").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
        guard file >= 0 else { return nil }
        flock(file, LOCK_EX)
    }

    func unlock() { close(file) }
}
