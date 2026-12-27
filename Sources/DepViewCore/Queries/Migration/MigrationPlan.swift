/// The order to move an app's pods in (US-11): steps that can each be a pull request of their
/// own, then the pods to solve, the ones that hold back the most first. Pure, like the report.
public struct MigrationPlan: Equatable, Sendable {
    /// Pods to move in one go.
    public struct Step: Equatable, Sendable {
        /// The pods whose packages to add, by name. More than one when they share a dependency:
        /// moving only one would leave what they share in the app twice.
        public let pods: [MigrationItem]
        /// What the pods share, by name: the reason to move them together. Empty for one pod.
        public let shared: [String]
        /// The pods that come with these packages, with nothing to add, by name.
        public let bringsAlong: [String]
        /// What the pods use that stays in CocoaPods for now, by name: another pod still needs
        /// it, or it isn't Ready. It could end up in the app twice.
        public let staysBehind: [String]

        /// How many pods leave CocoaPods with this step.
        public var size: Int { pods.count + bringsAlong.count }
    }

    /// A pod that isn't Ready.
    public struct Blocker: Equatable, Sendable {
        public let item: MigrationItem
        /// How many Ready pods wait for it.
        public let holdsBack: Int
        /// The pods that move with it, with nothing to solve of their own, by name.
        public let bringsAlong: [String]
    }

    /// The smallest first, then by name.
    public let steps: [Step]
    /// The ones that hold back the most pods first, then by name.
    public let blockers: [Blocker]

    /// The plan for `report`, made from the same `graph`.
    public init(_ report: MigrationReport, graph: DependencyGraph) {
        steps = Self.steps(report, uses: Self.uses(in: graph))
        blockers = report.items.filter { $0.status != .ready && $0.comesWith.isEmpty }.map { item in
            Blocker(item: item, holdsBack: report.items.filter { $0.waitsFor.contains(item.pod) }.count,
                    bringsAlong: report.items.filter { $0.status != .ready && $0.comesWith.contains(item.pod) }.map(\.pod)
                        .sorted(by: Self.byName))
        }.sorted { left, right in
            left.holdsBack != right.holdsBack ? left.holdsBack > right.holdsBack : Self.byName(left.item.pod, right.item.pod)
        }
    }

    private static func steps(_ report: MigrationReport, uses: [String: Set<String>]) -> [Step] {
        let movable = report.items.filter(\.canMoveNow)
        let canMove = Set(movable.map(\.pod))
        // Pods that use the same pod, or one another, join the same group.
        var groups: [(pods: [MigrationItem], uses: Set<String>)] = []
        for item in movable where item.comesWith.isEmpty {
            var group = (pods: [item], uses: uses[item.pod] ?? [item.pod])
            groups.removeAll { other in
                guard !other.uses.isDisjoint(with: group.uses) else { return false }
                group.pods += other.pods
                group.uses.formUnion(other.uses)
                return true
            }
            groups.append(group)
        }
        return groups.map { group in
            let users = Dictionary(group.pods.flatMap { uses[$0.pod] ?? [] }.map { ($0, 1) }, uniquingKeysWith: +)
            return Step(pods: group.pods.sorted { byName($0.pod, $1.pod) },
                        shared: users.filter { $0.value > 1 }.keys.sorted(by: byName),
                        bringsAlong: movable.filter { !$0.comesWith.isEmpty && group.uses.contains($0.pod) }.map(\.pod)
                            .sorted(by: byName),
                        staysBehind: group.uses.subtracting(canMove).sorted(by: byName))
        }.sorted { left, right in
            left.size != right.size ? left.size < right.size : byName(left.pods[0].pod, right.pods[0].pod)
        }
    }

    /// For each pod, itself and every pod it uses, directly or through others.
    private static func uses(in graph: DependencyGraph) -> [String: Set<String>] {
        let pods = MigrationAdvisor.pods(in: graph)
        var children: [String: [String]] = [:]
        for pod in pods.values {
            for parent in pod.parents { children[parent, default: []].append(pod.name) }
        }
        return pods.mapValues { pod in
            var seen: Set<String> = [pod.name]
            var queue = children[pod.name] ?? []
            while let next = queue.popLast() {
                if seen.insert(next).inserted { queue += children[next] ?? [] }
            }
            return seen
        }
    }

    /// By name, ignoring case (D-05). Names that differ only in case keep one order too.
    private static func byName(_ left: String, _ right: String) -> Bool {
        (left.lowercased(), left) < (right.lowercased(), right)
    }
}
