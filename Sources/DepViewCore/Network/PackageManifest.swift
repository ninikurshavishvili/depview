import Foundation

/// What depview reads from a Package.swift without running it.
struct PackageManifest: Equatable, Sendable {
    /// The library products it declares, in its order.
    let libraries: [String]
    let plugins: [String]

    /// nil when SwiftPM no longer opens it (US-06/AC8): the oldest tools version it takes is
    /// 4.0, and a manifest without one counts as 3.1.
    init?(_ text: String) {
        guard let first = text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) })
                .first(where: { !$0.isEmpty }),
              let match = first.firstMatch(of: #/^//\s*swift-tools-version\s*:\s*(\d+)/#.ignoresCase()),
              let major = Int(match.1), major >= 4 else { return nil }
        // A product that's commented out isn't one.
        let code = text.split(whereSeparator: \.isNewline)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
        libraries = Self.unique(code.matches(of: #/\.library\(\s*name:\s*"([^"\\]+)"/#).map { String($0.1) })
        // A plugin target is written the same way, but with a capability.
        plugins = Self.unique(code.matches(of: #/\.plugin\(\s*name:\s*"([^"\\]+)"\s*,\s*targets:/#).map { String($0.1) })
    }

    private static func unique(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }
}
