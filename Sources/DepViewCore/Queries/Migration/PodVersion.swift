/// A pod or package version like "5.8.1", "7.6" or "2.30909.1", compared number by number.
/// A missing number counts as 0, so 7.6 equals 7.6.0; a prerelease like 1.0.0-beta.1
/// comes before 1.0.0.
struct PodVersion: Comparable, Sendable, CustomStringConvertible {
    let numbers: [Int]
    let prerelease: String?
    let description: String

    /// nil for text that doesn't start with a number, like a branch name.
    init?(_ text: String) {
        let parts = text.split(separator: "-", maxSplits: 1)
        guard let main = parts.first else { return nil }
        let numbers = main.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !numbers.isEmpty, numbers.allSatisfy({ $0 != nil }) else { return nil }
        self.numbers = numbers.compactMap { $0 }
        prerelease = parts.count > 1 ? String(parts[1]) : nil
        description = text
    }

    /// The first number: the one a breaking release changes.
    var major: Int { numbers[0] }

    static func < (lhs: PodVersion, rhs: PodVersion) -> Bool {
        let count = max(lhs.numbers.count, rhs.numbers.count)
        let left = lhs.numbers + Array(repeating: 0, count: count - lhs.numbers.count)
        let right = rhs.numbers + Array(repeating: 0, count: count - rhs.numbers.count)
        if left != right { return left.lexicographicallyPrecedes(right) }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, _): return false
        case (_, nil): return true
        case let (left?, right?): return left < right
        }
    }

    static func == (lhs: PodVersion, rhs: PodVersion) -> Bool { !(lhs < rhs) && !(rhs < lhs) }
}
