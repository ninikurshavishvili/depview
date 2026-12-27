import Foundation

/// Everything the page from `depview open` shows, worked out here so it can be tested. The
/// page's script only lays it out and shows it.
///
/// The page is made to be shared, so nothing in the model comes from this Mac (NFR-08): no
/// folder of the project or of a local package, and no address with a user name in it.
/// Packages refer to each other by their place in `packages`, not by id.
public struct PageModel: Encodable, Equatable, Sendable {
    /// A graph with more packages than this opens with only the direct dependencies (US-13/AC5).
    public static let mostPackagesAtOnce = 60

    /// The project's name.
    public let project: String
    /// The line `tree` prints next to it: "31 packages · 16 direct · 9 levels" (D-17).
    public let summary: String
    /// True when the page should open with only the direct dependencies.
    public let startsCollapsed: Bool
    /// The project itself, then every package by name.
    public let packages: [Package]
    /// The direct dependencies that bring in packages of their own, most first, as in `stats`.
    public let bringsIn: [Weight]

    /// One box in the graph. Numbers are places in `packages`.
    public struct Package: Encodable, Equatable, Sendable {
        public let name: String
        /// The version and tags as `tree` shows them: "5.8.1 · pod", "branch main", "local".
        public let detail: String
        public let kind: Kind
        /// "MIT license", or "license unknown". nil for the project and local packages, which
        /// `stats` leaves out too.
        public let license: String?
        /// The package's web page, when it has a public address.
        public let link: String?
        /// How far right the box goes: the steps in the longest chain from the project.
        public let column: Int
        /// The box's place in its column, from the top.
        public let row: Int
        /// The packages this one uses directly.
        public let uses: [Int]
        /// The packages that use this one directly, the project among them if it does.
        public let usedBy: [Int]
        /// Every package on a path from the project to this one, without this one.
        public let above: [Int]
        /// Why it's in the project, in `why`'s words.
        public let why: [String]
        /// What it takes to remove it, and what that does.
        public let removal: [String]
        /// The packages that have to stop using it first.
        public let blockers: [Int]
        /// The packages that go away with it: the `+N` in `tree`.
        public let goesToo: [Int]
    }

    /// What a box's colour means, always next to a word that says the same (D-04, D-06).
    public enum Kind: String, Encodable, Sendable {
        case project, local, release
        /// On a branch or a commit.
        case unreleased
    }

    /// A bar in the "Brings in" view.
    public struct Weight: Encodable, Equatable, Sendable {
        public let package: Int
        /// Packages that are there only because of this one.
        public let count: Int
    }

    public init(graph: DependencyGraph) {
        let nodes = Self.ordered(graph)
        let place = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($1.id, $0) })
        func places(_ ids: [String]) -> [Int] { Set(ids.compactMap { place[$0] }).sorted() }

        let uses = nodes.map { places($0.children) }
        let parents = graph.parents()
        let usedBy = nodes.map { places(parents[$0.id, default: []]) }
        let columns = Self.columns(uses)
        let rows = Self.rows(columns: columns, uses: uses, usedBy: usedBy)
        let dominators = Dominators(graph)
        let names = nodes.map(\.name)

        packages = nodes.enumerated().map { index, node in
            let goesToo = places(dominators.packagesOnlyThrough(node.id))
            // A package that goes away anyway, in a cycle, doesn't have to stop using it first.
            let blockers = usedBy[index].filter { $0 != 0 && $0 != index && !goesToo.contains($0) }
            let isProject = index == 0
            return Package(
                name: node.name,
                detail: isProject ? "" : Self.detail(of: node),
                kind: isProject ? .project : node.isLocal ? .local : node.isUnreleased ? .unreleased : .release,
                license: isProject || node.isLocal ? nil : node.license.map { "\($0) license" } ?? "license unknown",
                link: isProject ? nil : Self.publicLink(node.url),
                column: columns[index], row: rows[index],
                uses: uses[index], usedBy: usedBy[index],
                above: Self.above(index, usedBy: usedBy),
                why: isProject ? [] : Self.why(node.name, project: names[0],
                                               through: dominators.through(node.id).compactMap { graph.nodes[$0]?.name },
                                               // In why's order, so the sentences are the same.
                                               usedBy: parents[node.id, default: []].compactMap { graph.nodes[$0]?.name },
                                               isDirect: usedBy[index].contains(0)),
                removal: isProject ? [] : Self.removal(node.name, project: names[0], isDirect: usedBy[index].contains(0),
                                                       blockers: blockers.map { names[$0] }, goesToo: goesToo.count),
                blockers: isProject ? [] : blockers,
                goesToo: isProject ? [] : goesToo)
        }
        bringsIn = uses[0].map { Weight(package: $0, count: dominators.onlyThrough(nodes[$0].id)) }
            .filter { $0.count > 0 }
            .sorted { ($1.count, names[$0.package], $0.package) < ($0.count, names[$1.package], $1.package) }

        let stats = GraphStats(graph: graph)
        project = stats.project
        summary = Self.summary(stats)
        startsCollapsed = stats.packages > Self.mostPackagesAtOnce
    }

    /// The project, then the packages by name. A pod and a package can share a name while an
    /// app moves; their ids differ.
    private static func ordered(_ graph: DependencyGraph) -> [DependencyNode] {
        let reachable = graph.reachableNodes()
        return Array(reachable.prefix(1)) + reachable.dropFirst()
            .sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }

    // MARK: - Wording

    /// The same line as `tree`'s (D-17); a test compares the two.
    private static func summary(_ stats: GraphStats) -> String {
        guard stats.packages > 0 else { return "no dependencies" }
        let packages: String
        switch stats.pods {
        case nil: packages = counted(stats.packages, "package")
        case stats.packages: packages = counted(stats.packages, "pod")
        case let pods?:
            packages = counted(stats.packages, "package")
                + " (\(counted(pods, "pod")), \(counted(stats.packages - pods, "Swift package")))"
        }
        var parts = [packages, "\(stats.direct) direct", counted(stats.maxDepth, "level")]
        if !stats.onBranch.isEmpty { parts.append("\(stats.onBranch.count) on a branch") }
        if !stats.onCommit.isEmpty { parts.append("\(stats.onCommit.count) on a commit") }
        return parts.joined(separator: " · ")
    }

    private static func detail(of node: DependencyNode) -> String {
        [node.versionText, node.isLocal ? "local" : nil, node.isPod ? "pod" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private static func why(_ name: String, project: String, through: [String], usedBy: [String],
                            isDirect: Bool) -> [String] {
        let users = usedBy.count > 5 ? usedBy.prefix(5) + ["\(usedBy.count - 5) more"] : usedBy[...]
        let who = switch usedBy.count {
        case 1 where isDirect: "\(project) uses it directly."
        case 1: "Only \(usedBy[0]) uses it directly, so that's where to remove \(name)."
        default: "Used directly by \(MigrationAdvisor.list(Array(users)))."
        }
        // With one user, "every path goes through" it says nothing new.
        guard !through.isEmpty, through != usedBy else { return [who] }
        return ["Every path to it goes through \(MigrationAdvisor.list(through)).", who]
    }

    private static func removal(_ name: String, project: String, isDirect: Bool, blockers: [String],
                                goesToo: Int) -> [String] {
        guard !blockers.isEmpty else {
            return [goesToo == 0 ? "Remove it from \(project), and only \(name) goes away."
                : "Remove it from \(project), and \(counted(goesToo, "package")) \(goesToo == 1 ? "goes" : "go") away with it."]
        }
        let shown = blockers.count > 5 ? blockers.prefix(5) + ["\(blockers.count - 5) more"] : blockers[...]
        let users = MigrationAdvisor.list((isDirect ? [project] : []) + shown)
        return ["\(users) must stop using it first.",
                goesToo == 0 ? "Then only \(name) goes away."
                    : "Then \(counted(goesToo, "package")) \(goesToo == 1 ? "goes" : "go") away with it."]
    }

    // MARK: - Private to this Mac

    /// The web page for a repository's address, or nil when there's none to share: a folder,
    /// a file:// address, or one with a user name or a password in it.
    static func publicLink(_ address: String?) -> String? {
        guard let address else { return nil }
        if let repository = GitHubRepository(address) { return repository.url }
        guard let url = URLComponents(string: address), let scheme = url.scheme, ["https", "http"].contains(scheme),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil, url.query == nil,
              url.fragment == nil else { return nil }
        return address
    }

    // MARK: - Layout

    /// The longest chain from the project to each package, so every line in the graph goes
    /// right. A line that closes a cycle is left out, and goes back.
    private static func columns(_ uses: [[Int]]) -> [Int] {
        // A depth-first walk, backwards, meets a package after everything that uses it.
        var finished: [Int] = []
        var seen: Set<Int> = []
        func visit(_ index: Int) {
            guard seen.insert(index).inserted else { return }
            uses[index].forEach(visit)
            finished.append(index)
        }
        visit(0)
        let order = Array(finished.reversed())
        var position = Array(repeating: 0, count: uses.count)
        for (step, index) in order.enumerated() { position[index] = step }

        var columns = Array(repeating: 0, count: uses.count)
        for index in order {
            for child in uses[index] where position[child] > position[index] {
                columns[child] = max(columns[child], columns[index] + 1)
            }
        }
        return columns
    }

    /// An order for each column that keeps packages near the ones they're connected to, so
    /// fewer lines cross: each takes the average place of its neighbours, a few times over.
    private static func rows(columns: [Int], uses: [[Int]], usedBy: [[Int]]) -> [Int] {
        var order = Array(repeating: [Int](), count: (columns.max() ?? 0) + 1)
        for (index, column) in columns.enumerated() { order[column].append(index) }

        // From 0 at the top to 1 at the bottom, so short and long columns compare.
        var height = Array(repeating: 0.5, count: columns.count)
        func measure(_ column: [Int]) {
            for (row, index) in column.enumerated() { height[index] = (Double(row) + 0.5) / Double(column.count) }
        }
        order.forEach(measure)
        func sort(_ column: Int, near neighbours: [[Int]]) {
            let target = order[column].map { index in
                let near = neighbours[index]
                return near.isEmpty ? height[index] : near.reduce(0) { $0 + height[$1] } / Double(near.count)
            }
            order[column] = zip(order[column], target).sorted { ($0.1, $0.0) < ($1.1, $1.0) }.map(\.0)
            measure(order[column])
        }
        for _ in 0..<4 {
            for column in order.indices.dropFirst() { sort(column, near: usedBy) }
            for column in order.indices.dropLast().reversed() { sort(column, near: uses) }
        }

        var rows = Array(repeating: 0, count: columns.count)
        for column in order {
            for (row, index) in column.enumerated() { rows[index] = row }
        }
        return rows
    }

    /// Every package that leads to `index`, directly or not.
    private static func above(_ index: Int, usedBy: [[Int]]) -> [Int] {
        var found: Set<Int> = []
        var queue = usedBy[index]
        while let next = queue.popLast() {
            if found.insert(next).inserted { queue += usedBy[next] }
        }
        return found.subtracting([index]).sorted()
    }
}
