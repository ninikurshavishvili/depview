import Foundation

/// Loads the pods of a CocoaPods project from its Podfile.lock, the file pod install
/// writes next to the Podfile. Needs neither Ruby nor CocoaPods.
public struct PodsLoader: GraphLoader {
    /// Shows each subspec, like Firebase/Analytics, as its own package. Off by default:
    /// subspecs are parts of one pod, so they show as that pod.
    public var keepsSubspecs: Bool

    public init(keepsSubspecs: Bool = false) {
        self.keepsSubspecs = keepsSubspecs
    }

    /// `location` is a Podfile.lock, or the folder that holds one. The graph's root is the
    /// project, named after that folder, and points at the pods in DEPENDENCIES.
    public func load(from location: URL) throws -> DependencyGraph {
        var isFolder: ObjCBool = false
        let file = FileManager.default.fileExists(atPath: location.path, isDirectory: &isFolder) && isFolder.boolValue
            ? location.appendingPathComponent("Podfile.lock") : location
        guard let data = try? Data(contentsOf: file), let text = String(data: data, encoding: .utf8),
              let lock = PodfileLock(text) else {
            throw DepViewError.unreadablePodfileLock(path: file.path)
        }
        return graph(of: lock, lockFile: file)
    }

    private func graph(of lock: PodfileLock, lockFile: URL) -> DependencyGraph {
        let folder = lockFile.deletingLastPathComponent()
        // Licenses come from the copies pod install puts in Pods/, when that folder is there.
        let podsFolder = folder.appendingPathComponent("Pods")
        let readsLicenses = FileManager.default.fileExists(atPath: podsFolder.path)
        let names = Set(lock.pods.map(\.name))
        // With subspecs apart, a dependency on a pod that has subspecs, like "Firebase",
        // means the subspecs pod install resolved for it.
        func ids(for dependency: String) -> [String] {
            guard keepsSubspecs else { return [podName(of: dependency)] }
            return names.contains(dependency)
                ? [dependency] : lock.pods.map(\.name).filter { podName(of: $0) == dependency }
        }

        var nodes: [String: DependencyNode] = [:]
        for pod in lock.pods {
            // Subspecs make one node for their pod, whose children are what they need from other pods.
            let id = keepsSubspecs ? pod.name : podName(of: pod.name)
            let isNew = nodes[id] == nil
            var node = nodes[id] ?? node(named: id, version: pod.version,
                                         source: lock.externalSources[podName(of: pod.name)], in: folder)
            if isNew, node.url == nil {
                node.specOrigin = lock.externalSources[podName(of: pod.name)] != nil ? .ownSource
                    : lock.specRepos[podName(of: pod.name)].map(SpecOrigin.repository) ?? .notRecorded
            }
            if isNew, readsLicenses, !node.isLocal {
                node.license = LicenseFile.license(inPackageAt: podsFolder.appendingPathComponent(podName(of: pod.name)))
            }
            node.children += pod.dependencies.flatMap(ids(for:)).filter { $0 != id }
            nodes[id] = node
        }

        // "podfile.lock" can't clash with a pod's name, as "demo.xcodeproj" can't with a package's.
        let rootID = lockFile.lastPathComponent.lowercased()
        nodes[rootID] = DependencyNode(id: rootID, name: folder.lastPathComponent, version: nil, url: folder.path,
                                       children: lock.directPods.flatMap(ids(for:)))
        for (id, node) in nodes {
            let children = node.children.filter { nodes[$0] != nil }
            nodes[id]?.children = sortedOnce(children)
        }
        // Leave out pods the project doesn't reach, so why and stats never find them.
        let reachable = Set(DependencyGraph(rootID: rootID, nodes: nodes).reachableNodes().map(\.id))
        return DependencyGraph(rootID: rootID, nodes: nodes.filter { reachable.contains($0.key) })
    }

    /// A pod's version and pin come from where it's from: the release in PODS for a spec
    /// repository, no version for a folder, and the branch, tag or commit for a git repository.
    private func node(named name: String, version: String, source: PodfileLock.Source?,
                      in folder: URL) -> DependencyNode {
        func node(version: String?, url: String?, pin: Pin?, commit: String? = nil) -> DependencyNode {
            DependencyNode(id: name, name: name, version: version, url: url, children: [], pin: pin, commit: commit,
                           source: .cocoapods)
        }
        switch source {
        case nil, .other:
            return node(version: version, url: nil, pin: .release)
        case .path(let path):
            // Like a local Swift package: a folder on this Mac, which isn't pinned.
            return node(version: nil, url: localFolder(path, in: folder).path, pin: nil)
        case .git(let url, let branch?, _, let commit):
            return node(version: branch, url: url, pin: .branch, commit: commit)
        case .git(let url, nil, _?, _):
            return node(version: version, url: url, pin: .release)
        case .git(let url, nil, nil, let commit?):
            return node(version: String(commit.prefix(7)), url: url, pin: .commit, commit: commit)
        case .git(let url, nil, nil, nil):
            // No branch, tag or commit recorded: the version in PODS, without guessing a pin.
            return node(version: version, url: url, pin: nil)
        }
    }
}

/// The folder a `:path` means. CocoaPods copies it from the Podfile to the lock file as it's
/// written: from the project's folder, "/absolute" or "~/in the home folder".
private func localFolder(_ path: String, in project: URL) -> URL {
    let expanded = (path as NSString).expandingTildeInPath
    let folder = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : project.appendingPathComponent(path)
    return folder.standardizedFileURL
}

/// The pod a subspec belongs to: "Firebase" for "Firebase/Analytics".
private func podName(of name: String) -> String {
    String(name.prefix { $0 != "/" })
}

/// Ids in name order, each once, so the same lock file always gives the same graph.
private func sortedOnce(_ ids: [String]) -> [String] {
    Set(ids).sorted { ($0.lowercased(), $0) < ($1.lowercased(), $1) }
}
