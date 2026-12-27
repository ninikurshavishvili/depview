import CryptoKit
import Foundation

/// Writes a `PageModel` as one HTML file that works on its own: Resources/page.html with the
/// project's data in it. The file loads nothing and sends nothing (NFR-08).
public struct HTMLRenderer: Sendable {
    public init() {}

    public func render(_ page: PageModel) throws -> String {
        let template = String(decoding: PackageResources.page_html, as: UTF8.self)
        return Self.fill(template, with: [
            "{{title}}": Self.escape(page.project),
            "{{policy}}": Self.policy(for: template),
            "{{data}}": try Self.data(page),
        ])
    }

    /// The model as JSON that's safe inside a script element (US-13/AC7): without "<", no name
    /// can close the element or open another. JSON has these characters only inside strings,
    /// where \u003c means the same.
    static func data(_ page: PageModel) throws -> String {
        let encoder = JSONEncoder()
        // Sorted, so the same project gives the same file (NFR-03).
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(page), as: UTF8.self)
            .replacingOccurrences(of: "<", with: "\\u003c")
            .replacingOccurrences(of: ">", with: "\\u003e")
            .replacingOccurrences(of: "&", with: "\\u0026")
    }

    /// Text for HTML outside of scripts.
    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// A content security policy that lets in the page's own style and script, named by their
    /// hashes, and nothing else: no other script, and no address at all (US-13/AC3).
    static func policy(for template: String) -> String {
        func hash(_ element: String) -> String {
            guard let start = template.range(of: "<\(element)>"),
                  let end = template.range(of: "</\(element)>", range: start.upperBound..<template.endIndex) else { return "'none'" }
            let digest = SHA256.hash(data: Data(template[start.upperBound..<end.lowerBound].utf8))
            return "'sha256-\(Data(digest).base64EncodedString())'"
        }
        return "default-src 'none'; style-src \(hash("style")); script-src \(hash("script")); "
            + "base-uri 'none'; form-action 'none'"
    }

    /// Puts each value in its place in one pass, so a project called "{{data}}" stays a name.
    private static func fill(_ template: String, with values: [String: String]) -> String {
        var result = ""
        var rest = template[...]
        while let start = rest.range(of: "{{"), let end = rest.range(of: "}}", range: start.upperBound..<rest.endIndex) {
            let name = String(rest[start.lowerBound..<end.upperBound])
            result += rest[..<start.lowerBound]
            result += values[name] ?? name
            rest = rest[end.upperBound...]
        }
        return result + rest
    }
}
