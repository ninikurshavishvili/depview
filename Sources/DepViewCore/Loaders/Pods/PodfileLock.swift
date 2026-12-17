/// The parts of a Podfile.lock that depview reads. CocoaPods writes the file in a small
/// part of YAML, so depview reads that part itself: no Ruby, CocoaPods or YAML library.
struct PodfileLock: Equatable, Sendable {
    /// COCOAPODS: the version of CocoaPods that wrote the file.
    var cocoaPodsVersion: String?

    /// Reads a Podfile.lock, or returns nil if the text isn't one.
    init?(_ text: String) {
        guard let sections = Self.parse(text)?.entries,
              sections.contains(where: { $0.key == "PODS" || $0.key == "COCOAPODS" }) else { return nil }
        let document = Value.map(sections)

        if let version = document["COCOAPODS"] {
            guard let text = version.text else { return nil }
            cocoaPodsVersion = text
        }
    }
}

// MARK: - The YAML that CocoaPods writes

extension PodfileLock {
    /// A value in the YAML that CocoaPods writes: text, a list of values, or keys with values.
    enum Value: Equatable, Sendable {
        case text(String)
        case list([Value])
        case map([Entry])

        struct Entry: Equatable, Sendable {
            let key: String
            let value: Value
        }

        /// The text, if this is text.
        var text: String? {
            if case .text(let text) = self { text } else { nil }
        }

        /// The items, if this is a list. A key with nothing below it is an empty list.
        var items: [Value]? {
            switch self {
            case .list(let items): items
            case .text(""): []
            default: nil
            }
        }

        /// The keys and values, if this is a map. A key with nothing below it is an empty map.
        var entries: [Entry]? {
            switch self {
            case .map(let entries): entries
            case .text(""): []
            default: nil
            }
        }

        /// The value for `key`, if this is a map that has it.
        subscript(key: String) -> Value? {
            entries?.first { $0.key == key }?.value
        }
    }

    /// Reads the YAML that CocoaPods writes: `key: value`, `key:` with a block below it,
    /// `- item` lists, items with their own list below (`- Name (1.0):`), and text in
    /// double or single quotes. Returns nil for anything else.
    static func parse(_ text: String) -> Value? {
        var reader = YAMLReader(text)
        return reader?.document()
    }
}

/// Reads lines by their indent: a block is the lines at one indent, and the value of a
/// `key:` line is the block indented further below it.
private struct YAMLReader {
    private struct Line {
        let indent: Int
        let text: Substring
    }

    private let lines: [Line]
    private var index = 0

    init?(_ text: String) {
        var lines: [Line] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let content = raw.drop { $0 == " " }
            var text = content
            while text.last?.isWhitespace == true { text = text.dropLast() }
            if text.isEmpty || text.hasPrefix("#") { continue }
            // YAML doesn't allow tabs in an indent.
            if text.hasPrefix("\t") { return nil }
            lines.append(Line(indent: raw.count - content.count, text: text))
        }
        self.lines = lines
    }

    /// The whole file, or nil if a line doesn't fit.
    mutating func document() -> PodfileLock.Value? {
        guard let first = lines.first, let value = block(at: first.indent), index == lines.count else { return nil }
        return value
    }

    /// The lines at `indent` from the current one: a list if they start with "- ", else a map.
    private mutating func block(at indent: Int) -> PodfileLock.Value? {
        let isList = lines[index].text.hasPrefix("- ")
        var items: [PodfileLock.Value] = []
        var entries: [PodfileLock.Value.Entry] = []
        while index < lines.count, lines[index].indent == indent {
            var text = lines[index].text
            guard text.hasPrefix("- ") == isList else { return nil }
            if isList { text = text.dropFirst(2) }
            index += 1
            guard let line = entry(text, indent: indent) else { return nil }
            if isList {
                items.append(line.key.map { .map([.init(key: $0, value: line.value)]) } ?? line.value)
            } else {
                guard let key = line.key else { return nil }
                entries.append(.init(key: key, value: line.value))
            }
        }
        // A line further right than this block belongs to no key.
        guard index == lines.count || lines[index].indent < indent else { return nil }
        return isList ? .list(items) : .map(entries)
    }

    /// One line's content: "key: value", "key:" with a block below it, or a value alone.
    private mutating func entry(_ text: Substring, indent: Int) -> (key: String?, value: PodfileLock.Value)? {
        let head: String
        let rest: Substring
        if text.first == "\"" || text.first == "'" {
            guard let quoted = Self.unquote(text) else { return nil }
            head = quoted.text
            rest = quoted.rest
        } else if text.hasSuffix(":") {
            head = String(text.dropLast())
            rest = ":"
        } else if let colon = text.range(of: ": ") {
            head = String(text[..<colon.lowerBound])
            rest = text[colon.lowerBound...]
        } else {
            return (nil, .text(String(text)))
        }

        if rest.isEmpty { return (nil, .text(head)) }
        guard rest.hasPrefix(":") else { return nil }
        let after = rest.dropFirst()
        if after.isEmpty {
            guard index < lines.count, lines[index].indent > indent else { return (head, .text("")) }
            guard let block = block(at: lines[index].indent) else { return nil }
            return (head, block)
        }
        guard after.hasPrefix(" ") else { return nil }
        let value = after.drop { $0 == " " }
        guard value.first == "\"" || value.first == "'" else { return (head, .text(String(value))) }
        guard let quoted = Self.unquote(value), quoted.rest.isEmpty else { return nil }
        return (head, .text(quoted.text))
    }

    /// The text inside the quotes that `text` starts with, and what follows them. In double
    /// quotes, \" and \\ stand for " and \; in single quotes, '' stands for '.
    private static func unquote(_ text: Substring) -> (text: String, rest: Substring)? {
        guard let quote = text.first else { return nil }
        var result = ""
        var rest = text.dropFirst()
        while let character = rest.popFirst() {
            if character == quote {
                guard quote == "'", rest.first == "'" else { return (result, rest) }
                rest.removeFirst()
                result.append("'")
            } else if quote == "\"", character == "\\" {
                guard let escaped = rest.popFirst(), escaped == "\"" || escaped == "\\" else { return nil }
                result.append(escaped)
            } else {
                result.append(character)
            }
        }
        return nil
    }
}
