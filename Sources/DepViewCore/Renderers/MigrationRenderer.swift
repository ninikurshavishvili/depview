import Foundation

/// Prints a `MigrationReport`: the answer first, then the pods grouped by status, worst
/// first, each with what to do next. Also as Markdown for an issue, and as JSON.
public struct MigrationRenderer: Sendable {
    public var style: Style
    /// Ready pods get their next step too, not just one line.
    public var verbose: Bool
    /// Long lines wrap at this many columns (D-11).
    public var width = 80
    /// A pod's name and version take at most this many columns on its row; a longer one
    /// gets a line of its own, so it doesn't push every pod's details right (US-05/AC7).
    static let nameWidth = 28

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
        let column = 2 + min(names.map(\.count).max() ?? 0, Self.nameWidth) + 2
        let indent = String(repeating: " ", count: column)

        for status in MigrationStatus.allCases {
            let items = report.items.enumerated().filter { $0.element.status == status }
            guard !items.isEmpty else { continue }
            lines.append(style.status(status, "\(status.label) (\(items.count))"))
            for (index, item) in items {
                var first = "  " + names[index].padding(toLength: column - 2, withPad: " ", startingAt: 0)
                if names[index].count > Self.nameWidth {
                    lines.append("  " + names[index])
                    first = indent
                }
                lines += wrap(item.reason, first: first, rest: indent)
                if status != .ready || verbose {
                    lines += wrap(item.nextStep, first: indent + style.dim("→") + " ", rest: indent + "  ",
                                  firstWidth: column + 2)
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    /// A table to paste into an issue or a pull request (US-05/AC3): the summary in bold,
    /// then one row per pod, with every pod's next step.
    public static func markdown(_ report: MigrationReport) -> String {
        var lines = ["**\(summary(report))**"]
        guard !report.items.isEmpty else { return lines[0] }
        lines += ["", "| Status | Pod | Version | Details | Next step |", "| --- | --- | --- | --- | --- |"]
        for item in report.items {
            let cells = [item.status.label, "`\(item.pod)`", item.version ?? "", item.reason, item.nextStep]
            lines.append("| " + cells.map(cell).joined(separator: " | ") + " |")
        }
        return lines.joined(separator: "\n")
    }

    /// A Markdown table cell: a "|" would end the cell early.
    private static func cell(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
    }

    /// Goes up when the JSON changes in a way that breaks existing readers (D-07).
    public static let schemaVersion = 1

    /// The report as JSON for scripts (US-05/AC4). Every key is always there, null
    /// included, and pods are in the same order as in the text.
    public static func json(_ report: MigrationReport) throws -> String {
        let document = Document(schemaVersion: schemaVersion, project: report.project,
                                summary: Summary(pods: report.items.count, ready: report.readyCount),
                                pods: report.items.map(Pod.init))
        return String(decoding: try JSONEncoder.depview.encode(document), as: UTF8.self)
    }

    private struct Document: Encodable {
        let schemaVersion: Int
        let project: String
        let summary: Summary
        let pods: [Pod]
    }

    private struct Summary: Encodable {
        let pods: Int
        let ready: Int
    }

    private struct Pod: Encodable {
        let pod: String
        let version: String?
        let status: MigrationStatus
        let reason: String
        let packageURL: String?
        let products: [String]
        let nextStep: String

        init(_ item: MigrationItem) {
            pod = item.pod
            version = item.version
            status = item.status
            reason = item.reason
            packageURL = item.packageURL
            products = item.products
            nextStep = item.nextStep
        }

        // Written out so nil becomes null instead of a missing key.
        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(pod, forKey: .pod)
            try container.encode(version, forKey: .version)
            try container.encode(status, forKey: .status)
            try container.encode(reason, forKey: .reason)
            try container.encode(packageURL, forKey: .packageURL)
            try container.encode(products, forKey: .products)
            try container.encode(nextStep, forKey: .nextStep)
        }

        private enum CodingKeys: String, CodingKey {
            case pod, version, status, reason, packageURL, products, nextStep
        }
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
