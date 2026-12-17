/// Prints a `MigrationReport`: the answer first, then the pods grouped by status, worst
/// first, each with what to do next. Also as Markdown for an issue, and as JSON.
public struct MigrationRenderer: Sendable {
    public var style: Style
    /// Ready pods get their next step too, not just one line.
    public var verbose: Bool
    /// Long lines wrap at this many columns (D-11).
    public var width = 80

    public init(style: Style = .plain, verbose: Bool = false) {
        self.style = style
        self.verbose = verbose
    }

    /// "MyApp: 9 of 14 pods can move to Swift Package Manager now." (D-01)
    public static func summary(_ report: MigrationReport, name: String? = nil) -> String {
        let project = name ?? report.project
        let count = report.items.count
        switch (count, report.readyCount) {
        case (0, _): return "\(project) has no pods."
        case (1, 1): return "\(project): its only pod can move to Swift Package Manager."
        case let (count, ready) where ready == count:
            return "\(project): all \(count) pods can move to Swift Package Manager."
        case let (count, ready):
            return "\(project): \(ready) of \(count) \(count == 1 ? "pod" : "pods") can move to Swift Package Manager now."
        }
    }

    public func text(_ report: MigrationReport) -> String {
        var lines = [Self.summary(report, name: style.bold(report.project))]
        guard !report.items.isEmpty else { return lines[0] }
        lines.append("")

        // The pod and its version in one column, the reason and next step in the next.
        let names = report.items.map { [$0.pod, $0.version].compactMap { $0 }.joined(separator: " ") }
        let column = 2 + (names.map(\.count).max() ?? 0) + 2
        let indent = String(repeating: " ", count: column)

        for status in MigrationStatus.allCases {
            let items = report.items.enumerated().filter { $0.element.status == status }
            guard !items.isEmpty else { continue }
            lines.append(style.status(status, "\(status.label) (\(items.count))"))
            for (index, item) in items {
                let first = "  " + names[index].padding(toLength: column - 2, withPad: " ", startingAt: 0)
                lines += wrap(item.reason, first: first, rest: indent)
                if status != .ready || verbose {
                    lines += wrap(item.nextStep, first: indent + style.dim("→") + " ", rest: indent + "  ",
                                  firstWidth: column + 2)
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    /// `text` split into lines of at most `width` columns, at spaces: the first after
    /// `first`, the others after `rest`. `firstWidth` is how many columns `first` takes,
    /// when escape codes make it longer than it looks.
    private func wrap(_ text: String, first: String, rest: String, firstWidth: Int? = nil) -> [String] {
        // Too little room to wrap usefully: keep it on one line.
        guard width - rest.count >= 30 else { return [first + text] }
        var lines: [String] = []
        var line = ""
        var prefix = first
        var used = firstWidth ?? first.count
        for word in text.split(separator: " ", omittingEmptySubsequences: true) {
            if !line.isEmpty, used + line.count + 1 + word.count > width {
                lines.append(prefix + line)
                prefix = rest
                used = rest.count
                line = ""
            }
            line += (line.isEmpty ? "" : " ") + word
        }
        lines.append(prefix + line)
        return lines
    }
}
