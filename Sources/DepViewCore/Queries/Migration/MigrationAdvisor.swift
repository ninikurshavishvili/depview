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
    public var nextStep: String
    /// For a Ready pod, the pods that keep it in CocoaPods: they aren't Ready, and depend on
    /// it directly or through others. Sorted by name; empty when the pod can move now (US-10).
    public var waitsFor: [String] = []
    /// The pods this one comes with, when it has no package of its own to add (US-05/AC6).
    var comesWith: [String] = []

    /// True when the pod's package can be added now, without the library ending up in the app twice.
    public var canMoveNow: Bool { status == .ready && waitsFor.isEmpty }

    /// "✓ Ready", or "» Waiting" for a Ready pod that has to wait (D-12). Waiting isn't a status
    /// of its own, so `--fail-on` and scripts that read the JSON keep working.
    public var label: String { waitsFor.isEmpty ? status.label : "» Waiting" }
}

/// The answer to `depview migrate`: every pod in a Podfile.lock, worst status first.
public struct MigrationReport: Equatable, Sendable {
    /// The project's name: its folder.
    public let project: String
    /// Sorted by status, worst first, with waiting pods before the other Ready ones, then by pod name.
    public let items: [MigrationItem]

    /// How many pods are Ready, the ones that wait for other pods included.
    public var readyCount: Int { items.filter { $0.status == .ready }.count }

    /// How many pods can move now: Ready, and no pod that stays in CocoaPods needs them (D-16).
    public var canMoveNowCount: Int { items.filter(\.canMoveNow).count }

    /// The Ready pods that wait for other pods.
    public var waiting: [MigrationItem] { items.filter { !$0.waitsFor.isEmpty } }

    /// Throws when a pod has one of `statuses`, for `--fail-on` (US-07).
    public func check(noPodIs statuses: [MigrationStatus]) throws {
        let pods = items.filter { statuses.contains($0.status) }.map(\.pod)
        guard !pods.isEmpty else { return }
        // In the report's order, each once.
        throw DepViewError.podsWithStatus(MigrationStatus.allCases.filter(statuses.contains), pods: pods)
    }
}

/// Decides each pod's `MigrationStatus` from the lock file, depview's mapping table and
/// any facts about the pods' repositories. Pure: it reads no files and uses no network,
/// so every rule is tested offline.
public struct MigrationAdvisor: Sendable {
    public var mapping: MappingTable
    /// Facts by pod name. The mapping table wins over them.
    public var facts: [String: PodFacts]
    /// Today, to tell how long ago a repository last changed.
    public var now: Date

    public init(mapping: MappingTable, facts: [String: PodFacts] = [:], now: Date = Date()) {
        self.mapping = mapping
        self.facts = facts
        self.now = now
    }

    /// A report for the pods in `pods`, a graph from `PodsLoader(keepsSubspecs: true)`:
    /// subspecs are kept, so the advisor knows which ones the Podfile lists.
    public func advise(_ pods: DependencyGraph) -> MigrationReport {
        let found = Self.pods(in: pods)
        var final: [String: MigrationItem] = [:]
        var visiting = Set<String>()
        // Pods that "come with" others, so they have no advice of their own.
        var followers = Set<String>()

        // Pods that only come in through other pods follow those pods (US-05/AC6), so a
        // pod's status needs its parents' first.
        // Pods are visited by name, so a pod cycle gives the same report on every run (US-10/AC8).
        func item(for name: String) -> MigrationItem {
            if let item = final[name] { return item }
            guard let pod = found[name] else { preconditionFailure("\(name) isn't a pod") }
            visiting.insert(name)
            defer { visiting.remove(name) }
            var result = ownItem(for: pod, root: pods.nodes[pods.rootID]?.url)
            if !pod.isDirect, !pod.isLocal, !pod.parents.isEmpty, pod.parents.allSatisfy({ !visiting.contains($0) }) {
                let parents = pod.parents.sorted().map(item(for:))
                if parents.allSatisfy({ $0.status == .ready || $0.status == .partial }) {
                    result = comesWith(pod, ancestors: Self.bringers(of: name, in: found, followers: followers),
                                       status: parents.contains { $0.status == .partial } ? .partial : .ready)
                    followers.insert(name)
                }
            }
            final[name] = result
            return result
        }

        let statuses = found.keys.sorted().map(item(for:))
        let blockers = Set(statuses.filter { $0.status != .ready }.map(\.pod))
        let items = statuses.map { Self.waiting($0, for: blockers, in: found) }.sorted { left, right in
            if left.status != right.status { return left.status.rank < right.status.rank }
            if left.canMoveNow != right.canMoveNow { return right.canMoveNow }
            return left.pod.lowercased() < right.pod.lowercased()
        }
        return MigrationReport(project: pods.nodes[pods.rootID]?.name ?? "", items: items)
    }

    /// The pods whose repositories the online checks should look at: the ones the mapping table
    /// has nothing on, except those that come with a pod that can move. By name.
    public func podsToCheck(in graph: DependencyGraph) -> [PodToCheck] {
        let found = Self.pods(in: graph)
        return advise(graph).items.compactMap { item in
            guard item.status == .unknown, let pod = found[item.pod],
                  ([pod.name] + pod.usedSubspecs).allSatisfy({ mapping.entry(for: $0) == nil }) else { return nil }
            return PodToCheck(pod.node, named: pod.name)
        }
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
        /// The subspecs other pods list, which count for a pod the Podfile doesn't list.
        var subspecsOthersList = Set<String>()
        /// The pods with a subspec or pod that depends on this one.
        var parents = Set<String>()

        var isLocal: Bool { node.isLocal }

        /// US-04/AC4: the subspecs the Podfile lists, or for a pod it doesn't list, the ones other pods list.
        var usedSubspecs: [String] { isDirect ? directSubspecs : subspecsOthersList.sorted() }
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
                if child.contains("/") { pods[podName(of: child)]?.subspecsOthersList.insert(child) }
            }
        }
        return pods
    }

    /// The pods with advice of their own that bring `name` in: its parents, or for a parent that
    /// itself comes with other pods, those pods, through any number of pods in between.
    static func bringers(of name: String, in pods: [String: Pod], followers: Set<String>) -> [String] {
        var found = Set<String>()
        var seen: Set<String> = [name]
        var queue = Array(pods[name]?.parents ?? [])
        while let next = queue.popLast() {
            guard seen.insert(next).inserted, let pod = pods[next] else { continue }
            if followers.contains(next) { queue += pod.parents } else { found.insert(next) }
        }
        return found.sorted { $0.lowercased() < $1.lowercased() }
    }

    /// `item` with the `blockers` it waits for: a Ready pod stays in CocoaPods while a pod there
    /// needs it, however many pods are in between (US-10/AC1, AC2).
    static func waiting(_ item: MigrationItem, for blockers: Set<String>, in pods: [String: Pod]) -> MigrationItem {
        guard item.status == .ready else { return item }
        var seen: Set<String> = [item.pod]
        var queue = Array(pods[item.pod]?.parents ?? [])
        while let next = queue.popLast() {
            guard seen.insert(next).inserted, let pod = pods[next] else { continue }
            queue += pod.parents
        }
        var item = item
        item.waitsFor = seen.intersection(blockers).sorted { ($0.lowercased(), $0) < ($1.lowercased(), $1) }
        if !item.waitsFor.isEmpty {
            let add = "Add "
            item.nextStep = "Solve \(shortList(item.waitsFor)) first. "
                + (item.nextStep.hasPrefix(add) ? "Then add " + item.nextStep.dropFirst(add.count) : item.nextStep)
        }
        return item
    }

    // MARK: - Statuses

    /// The pod's status from its own entry, before looking at who brings it in.
    private func ownItem(for pod: Pod, root: String?) -> MigrationItem {
        if pod.isLocal {
            let path = Self.relativePath(of: pod.node.url ?? "", from: root ?? "")
            return item(pod, .local, reason: path, nextStep: "Add a Package.swift to \(path).")
        }
        let names = pod.usedSubspecs.isEmpty ? [pod.name] : pod.usedSubspecs
        let entries = names.map { ($0, mapping.entry(for: $0)) }
        let known = entries.compactMap(\.1)
        guard !known.isEmpty else {
            if let facts = facts[pod.name] { return itemFromFacts(facts, for: pod) }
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
        let package = products.isEmpty ? Self.display(url) : "\(Self.display(url)), \(Self.productsText(products))"
        let add = "add " + package
        let locked = pod.node.isUnreleased ? nil : pod.node.version.flatMap(PodVersion.init)
        func withNotes(_ step: String) -> String { ([step] + notes).joined(separator: " ") }

        if let locked, let minVersion, locked.major < minVersion.major {
            return item(pod, .partial, reason: "Swift package from \(minVersion) (major update)",
                        url: url, products: products,
                        nextStep: withNotes("Plan the \(locked.major) → \(minVersion.major) upgrade, then \(add), from \(minVersion)."))
        }
        // Within the same major version, the package's first release can be a little newer.
        let from = [locked, minVersion].compactMap { $0 }.max().map { ", from \($0)" } ?? ""
        return item(pod, .ready, reason: products.isEmpty ? package + ", several products" : package, url: url,
                    products: products, nextStep: withNotes(Self.capitalized(add) + from + "."))
    }

    /// A pod's status from what depview found out about its repository.
    private func itemFromFacts(_ facts: PodFacts, for pod: Pod) -> MigrationItem {
        let shown = facts.repositoryURL.map(Self.display)
        let choice = Self.choose(from: facts.libraries, plugins: facts.plugins, for: pod)
        switch facts.swiftPackage {
        case .release?, .defaultBranchOnly?:
            guard let url = facts.repositoryURL, let shown else { break }
            guard !facts.libraries.isEmpty || !facts.plugins.isEmpty else {
                return item(pod, .unknown, reason: "Has a Package.swift, but no library depview can read in it", url: url,
                            nextStep: "Look for the product to add in \(shown)'s Package.swift.")
            }
            if case .release(let version)? = facts.swiftPackage {
                return versioned(pod, url: url, products: choice.products, minVersion: PodVersion(version), notes: choice.notes)
            }
            return item(pod, .partial, reason: "Swift package only on its default branch, not in a release",
                        url: url, products: choice.products,
                        nextStep: (["Ask upstream for a release with it, or add \(shown) on a branch."] + choice.notes).joined(separator: " "))
        case .none?:
            if let reason = abandonment(facts) {
                return item(pod, .abandoned, reason: reason, url: facts.repositoryURL, nextStep: "Replace it.")
            }
            let issues = shown.flatMap { $0.hasPrefix("github.com/") ? " Issues: \($0)/issues" : nil } ?? ""
            return item(pod, .noSwiftPM, reason: shown ?? "No Swift package", url: facts.repositoryURL,
                        nextStep: "Ask upstream, use a fork, or replace it." + issues)
        case nil:
            break
        }
        return item(pod, .unknown, reason: facts.obstacle?.reason ?? "Couldn't check its repository", url: facts.repositoryURL,
                    nextStep: facts.obstacle?.nextStep(repository: shown) ?? "Look for a Package.swift in \(shown ?? "its repository").")
    }

    /// The products that replace the pod, only when that's clear (US-06/AC9): the library named
    /// like the pod, or like the subspecs the app uses ("CocoaLumberjack/Swift" is
    /// CocoaLumberjackSwift), or the only library. Otherwise none, with the products in a note.
    /// A package with plugins may replace a tool, like SwiftLint, and then its only library
    /// isn't what the pod was for.
    static func choose(from libraries: [String], plugins: [String] = [], for pod: Pod) -> (products: [String], notes: [String]) {
        func library(named name: String) -> String? {
            libraries.first { $0.lowercased() == name.lowercased() }
        }
        let main = library(named: pod.name) ?? (libraries.count == 1 && plugins.isEmpty ? libraries[0] : nil)
        let subspecs = pod.usedSubspecs
        let own = subspecs.map { library(named: $0.replacingOccurrences(of: "/", with: "")) }
        let products = unique((subspecs.isEmpty ? [main] : own.map { $0 ?? main }).compactMap { $0 })
        guard !products.isEmpty else {
            let all = libraries + plugins
            let shown = all.count > 6 ? Array(all.prefix(5)) + ["\(all.count - 5) more"] : all
            return ([], all.isEmpty ? [] : ["Pick the products you use: \(list(shown))."])
        }
        // The pod's library may leave out an optional subspec, and Package.swift doesn't say.
        let unmatched = zip(subspecs, own).filter { $0.1 == nil }.map(\.0)
        return (products, unmatched.isEmpty ? [] : ["Check that it includes \(list(unmatched))."])
    }

    /// Why a repository without a Swift package counts as abandoned, or nil: archived, or
    /// no change in 24 months.
    private func abandonment(_ facts: PodFacts) -> String? {
        let onGitHub = facts.repositoryURL.map { Self.display($0).hasPrefix("github.com/") } ?? false
        if facts.isArchived { return "archived\(onGitHub ? " on GitHub" : ""), no Swift package" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let lastPush = facts.lastPush,
              let cutoff = calendar.date(byAdding: .month, value: -24, to: now), lastPush < cutoff else { return nil }
        let month = calendar.dateComponents([.year, .month], from: lastPush)
        return String(format: "no changes since %04d-%02d, no Swift package", month.year ?? 0, month.month ?? 0)
    }

    private func comesWith(_ pod: Pod, ancestors: [String], status: MigrationStatus) -> MigrationItem {
        let names = Self.shortList(ancestors)
        var item = item(pod, status, reason: "comes with \(names)",
                        nextStep: status == .ready ? "Nothing to add: it comes with \(names)." : "Nothing to add: it moves with \(names).")
        item.comesWith = ancestors
        return item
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

    /// The first three names, and how many more there are: "A, B, C and 2 more".
    static func shortList(_ names: [String]) -> String {
        list(names.count > 3 ? Array(names.prefix(3)) + ["\(names.count - 3) more"] : names)
    }

    /// `path` relative to the folder `base`, like "../MyLib", the way a Podfile writes it.
    static func relativePath(of path: String, from base: String) -> String {
        let target = components(path)
        let from = components(base)
        var common = 0
        while common < min(target.count, from.count), target[common] == from[common] { common += 1 }
        let parts = Array(repeating: "..", count: from.count - common) + target[common...]
        return parts.isEmpty ? "." : parts.joined(separator: "/")
    }

    /// A path's components, with "." and ".." resolved without touching the disk. macOS's
    /// /tmp, /var and /etc are links into /private, and Foundation drops "/private" only from
    /// paths that exist, so it's dropped here from every path alike.
    private static func components(_ path: String) -> [String] {
        var parts = URL(fileURLWithPath: path).standardized.pathComponents
        if parts.count > 2, parts[1] == "private", ["tmp", "var", "etc"].contains(parts[2]) { parts.remove(at: 1) }
        return parts
    }

    private static func unique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }

    private static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}
