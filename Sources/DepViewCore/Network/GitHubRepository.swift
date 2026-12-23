import Foundation

/// A repository on github.com.
struct GitHubRepository: Hashable, Sendable {
    let owner: String
    let name: String

    /// Reads the ways a podspec or a Podfile writes a GitHub address, like
    /// "https://github.com/acme/Kit.git" or "git@github.com:acme/Kit.git". nil for anything else.
    init?(_ address: String) {
        var text = address.trimmingCharacters(in: .whitespaces)
        if let scheme = text.range(of: "://") { text = String(text[scheme.upperBound...]) }
        // A user name, or a user name and password, before the server.
        if let at = text.firstIndex(of: "@"), !text[..<at].contains("/") { text = String(text[text.index(after: at)...]) }
        let parts = text.split(whereSeparator: { $0 == "/" || $0 == ":" }).map(String.init)
        guard parts.count == 3, ["github.com", "www.github.com"].contains(parts[0].lowercased()) else { return nil }
        let name = parts[2].hasSuffix(".git") ? String(parts[2].dropLast(4)) : parts[2]
        func isPlain(_ text: String) -> Bool {
            !text.isEmpty && text != "." && text != ".." && text.unicodeScalars.allSatisfy { scalar in
                scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || "-_.".unicodeScalars.contains(scalar))
            }
        }
        guard isPlain(parts[1]), isPlain(name) else { return nil }
        owner = parts[1]
        self.name = name
    }

    var url: String { "https://github.com/\(owner)/\(name)" }
}
