import Foundation

/// What depview reads from a Package.swift without running it.
struct PackageManifest: Equatable, Sendable {
    /// The library products it declares, in its order.
    let libraries: [String]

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
        var seen = Set<String>()
        libraries = code.matches(of: #/\.library\(\s*name:\s*"([^"\\]+)"/#).map { String($0.1) }
            .filter { seen.insert($0).inserted }
    }
}
