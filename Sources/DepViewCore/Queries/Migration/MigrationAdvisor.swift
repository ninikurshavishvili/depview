import Foundation

/// One pod in a migration report: its status, why, and what to do about it (D-09).
public struct MigrationItem: Equatable, Sendable {
    /// The pod's name, without a subspec: "Firebase".
    public let pod: String
    /// The locked version, or "branch main" / "commit 0687f71"; nil for a local pod.
    public let version: String?
    public let status: MigrationStatus
    /// Why the pod has its status, e.g. "github.com/Alamofire/Alamofire, product Alamofire".
    public let reason: String
    /// The Swift package to add, when there's one.
    public let packageURL: String?
    public let products: [String]
    /// What to do next, as a sentence.
    public let nextStep: String
}

/// The answer to `depview migrate`: every pod in a Podfile.lock, worst status first.
public struct MigrationReport: Equatable, Sendable {
    /// The project's name: its folder.
    public let project: String
    /// Sorted by status, worst first, then by pod name.
    public let items: [MigrationItem]

    /// How many pods are Ready.
    public var readyCount: Int { items.filter { $0.status == .ready }.count }
}

/// Decides each pod's `MigrationStatus` from the lock file and depview's mapping table.
/// Pure: it reads no files and uses no network, so every rule is tested offline.
public struct MigrationAdvisor: Sendable {
    public var mapping: MappingTable

    public init(mapping: MappingTable) {
        self.mapping = mapping
    }

    /// A report for the pods in `pods`, a graph from `PodsLoader(keepsSubspecs: true)`:
    /// subspecs are kept, so the advisor knows which ones the Podfile lists.
    public func advise(_ pods: DependencyGraph) -> MigrationReport {
        let found = Self.pods(in: pods)
        var final: [String: MigrationItem] = [:]
        var visiting = Set<String>()

        // Pods that only come in through other pods follow those pods (US-05/AC6), so a
        // pod's status needs its parents' first.
        func item(for name: String) -> MigrationItem {
            if let item = final[name] { return item }
            guard let pod = found[name] else { preconditionFailure("\(name) isn't a pod") }
            visiting.insert(name)
            defer { visiting.remove(name) }
            var result = ownItem(for: pod, root: pods.nodes[pods.rootID]?.url)
            if !pod.isDirect, !pod.isLocal, !pod.parents.isEmpty, pod.parents.allSatisfy({ !visiting.contains($0) }) {
                let parents = pod.parents.map(item(for:))
                if parents.allSatisfy({ $0.status == .ready || $0.status == .partial }) {
                    result = comesWith(pod, ancestors: directAncestors(of: name, in: found),
                                       status: parents.contains { $0.status == .partial } ? .partial : .ready)
                }
            }
            final[name] = result
            return result
        }

        let items = found.keys.map(item(for:)).sorted { left, right in
            left.status != right.status ? left.status.rank < right.status.rank
                : left.pod.lowercased() < right.pod.lowercased()
        }
        return MigrationReport(project: pods.nodes[pods.rootID]?.name ?? "", items: items)
    }

    // MARK: - Pods

    /// A pod with every subspec of it the lock file has, gathered from the graph.
    struct Pod {
        let name: String
        var node: DependencyNode
        /// True when the Podfile lists the pod or one of its subspecs.
        var isDirect = false
        /// The subspecs the Podfile lists, like "Firebase/Crashlytics".
        var directSubspecs: [String] = []
        /// The pods with a subspec or pod that depends on this one.
        var parents = Set<String>()

        var isLocal: Bool { node.isLocal }
    }

    /// "Firebase" for "Firebase/Analytics".
    static func podName(of id: String) -> String {
        id.firstIndex(of: "/").map { String(id[..<$0]) } ?? id
    }

    static func pods(in graph: DependencyGraph) -> [String: Pod] {
        var pods: [String: Pod] = [:]
        for (id, node) in graph.nodes where id != graph.rootID && node.isPod {
            let name = podName(of: id)
            if pods[name] == nil { pods[name] = Pod(name: name, node: node) }
        }
        for child in graph.nodes[graph.rootID]?.children ?? [] {
            let name = podName(of: child)
            pods[name]?.isDirect = true
            if child.contains("/") { pods[name]?.directSubspecs.append(child) }
        }
        for (id, node) in graph.nodes where id != graph.rootID {
            let parent = podName(of: id)
            for child in node.children where podName(of: child) != parent {
                pods[podName(of: child)]?.parents.insert(parent)
            }
        }
        return pods
    }

    /// The pods the Podfile lists that bring `name` in, through any number of other pods.
    private func directAncestors(of name: String, in pods: [String: Pod]) -> [String] {
        var found = Set<String>()
        var seen: Set<String> = [name]
        var queue = Array(pods[name]?.parents ?? [])
        while let next = queue.popLast() {
            guard seen.insert(next).inserted, let pod = pods[next] else { continue }
            if pod.isDirect { found.insert(next) } else { queue += pod.parents }
        }
        return found.sorted { $0.lowercased() < $1.lowercased() }
    }

    // MARK: - Statuses

    /// The pod's status from its own entry, before looking at who brings it in.
    private func ownItem(for pod: Pod, root: String?) -> MigrationItem {
        if pod.isLocal {
            let path = Self.relativePath(of: pod.node.url ?? "", from: root ?? "")
            return item(pod, .local, reason: path, nextStep: "Add a Package.swift to \(path).")
        }
        let names = pod.directSubspecs.isEmpty ? [pod.name] : pod.directSubspecs
        let entries = names.map { ($0, mapping.entry(for: $0)) }
        let known = entries.compactMap(\.1)
        guard !known.isEmpty else {
            return item(pod, .unknown, reason: "Not in depview's list, and not checked online",
                        nextStep: "Look for a Package.swift in its repository.")
        }
        let url = known[0].packageURL
        let products = Self.unique(known.flatMap(\.products))
        let missing = entries.filter { $0.1 == nil }.map(\.0)
        if !missing.isEmpty {
            return item(pod, .unknown, reason: "depview's list doesn't cover \(Self.list(missing))",
                        url: url, products: products,
                        nextStep: "Look for \(Self.list(missing)) in \(Self.display(url)), or keep \(missing.count == 1 ? "it" : "them") in CocoaPods.")
        }
        let withoutProducts = known.filter(\.products.isEmpty)
        if !withoutProducts.isEmpty {
            let names = Self.list(withoutProducts.map(\.pod))
            let notes = withoutProducts.compactMap(\.notes).joined(separator: " ")
            return item(pod, .partial, reason: "No Swift package product for \(names)", url: url, products: products,
                        nextStep: "Keep \(names) in CocoaPods until the package has \(withoutProducts.count == 1 ? "it" : "them"), or replace \(withoutProducts.count == 1 ? "it" : "them"). \(notes)"
                            .trimmingCharacters(in: .whitespaces))
        }
        let minVersion = known.compactMap { $0.minVersion.flatMap(PodVersion.init) }.max()
        let notes = known.compactMap(\.notes)
        return versioned(pod, url: url, products: products, minVersion: minVersion, notes: notes)
    }

    /// Ready, or Partial when the package's first release is a major version ahead.
    private func versioned(_ pod: Pod, url: String, products: [String], minVersion: PodVersion?,
                           notes: [String]) -> MigrationItem {
        let add = "add \(Self.display(url)), \(Self.productsText(products))"
        let locked = pod.node.isUnreleased ? nil : pod.node.version.flatMap(PodVersion.init)
        func withNotes(_ step: String) -> String { ([step] + notes).joined(separator: " ") }

        if let locked, let minVersion, locked.major < minVersion.major {
            return item(pod, .partial, reason: "Swift package from \(minVersion) (major update)",
                        url: url, products: products,
                        nextStep: withNotes("Plan the \(locked.major) → \(minVersion.major) upgrade, then \(add), from \(minVersion)."))
        }
        // Within the same major version, the package's first release can be a little newer.
        let from = [locked, minVersion].compactMap { $0 }.max().map { ", from \($0)" } ?? ""
        return item(pod, .ready, reason: "\(Self.display(url)), \(Self.productsText(products))", url: url,
                    products: products, nextStep: withNotes(Self.capitalized(add) + from + "."))
    }

    private func comesWith(_ pod: Pod, ancestors: [String], status: MigrationStatus) -> MigrationItem {
        let names = Self.list(ancestors.count > 3 ? Array(ancestors.prefix(3)) + ["\(ancestors.count - 3) more"] : ancestors)
        return item(pod, status, reason: "comes with \(names)",
                    nextStep: status == .ready ? "Nothing to add: it comes with \(names)." : "Nothing to add: it moves with \(names).")
    }

    private func item(_ pod: Pod, _ status: MigrationStatus, reason: String, url: String? = nil,
                      products: [String] = [], nextStep: String) -> MigrationItem {
        MigrationItem(pod: pod.name, version: pod.node.versionText, status: status, reason: reason,
                      packageURL: url, products: products, nextStep: nextStep)
    }

    // MARK: - Wording

    /// "github.com/Alamofire/Alamofire" for "https://github.com/Alamofire/Alamofire.git".
    static func display(_ url: String) -> String {
        var text = url
        for prefix in ["https://", "http://"] where text.hasPrefix(prefix) { text.removeFirst(prefix.count) }
        if text.hasSuffix(".git") { text.removeLast(4) }
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    /// "product Alamofire", "products RxSwift and RxCocoa".
    static func productsText(_ products: [String]) -> String {
        (products.count == 1 ? "product " : "products ") + list(products)
    }

    /// "A", "A and B", "A, B and C".
    static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
    }

    /// `path` relative to the folder `base`, like "../MyLib", the way a Podfile writes it.
    static func relativePath(of path: String, from base: String) -> String {
        let target = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
        let from = URL(fileURLWithPath: base).standardizedFileURL.pathComponents
        var common = 0
        while common < min(target.count, from.count), target[common] == from[common] { common += 1 }
        let parts = Array(repeating: "..", count: from.count - common) + target[common...]
        return parts.isEmpty ? "." : parts.joined(separator: "/")
    }

    private static func unique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }

    private static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}
