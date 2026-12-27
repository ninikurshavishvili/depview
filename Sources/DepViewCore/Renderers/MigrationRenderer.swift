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
    /// This many Unknown pods with the same reason and next step print as one block (US-05/AC8).
    /// So do this many pods that wait for the same pods.
    static let blockSize = 3

    public init(style: Style = .plain, verbose: Bool = false) {
        self.style = style
        self.verbose = verbose
    }

    /// "MyApp: 9 of 14 pods can move to Swift Package Manager now. 2 more wait for LegacyKit." (D-01)
    public static func summary(_ report: MigrationReport) -> String {
        [canMove(report), waiting(report)].compactMap { $0 }.joined(separator: " ")
    }

    /// "MyApp: 9 of 14 pods can move to Swift Package Manager now."
    private static func canMove(_ report: MigrationReport, name: String? = nil) -> String {
        let project = name ?? report.project
        let count = report.items.count
        switch (count, report.canMoveNowCount) {
        case (0, _): return "\(project) has no pods."
        case (1, 1): return "\(project): its only pod can move to Swift Package Manager."
        case let (count, ready) where ready == count:
            return "\(project): all \(count) pods can move to Swift Package Manager."
        case let (count, ready):
            return "\(project): \(ready) of \(count) \(count == 1 ? "pod" : "pods") can move to Swift Package Manager now."
        }
    }

    /// "2 more wait for LegacyKit.", or nil when no pod waits. Several blockers are too many
    /// for one line, and each pod names its own (US-10/AC5).
    private static func waiting(_ report: MigrationReport) -> String? {
        let waiting = report.waiting
        guard !waiting.isEmpty else { return nil }
        let blockers = Set(waiting.flatMap(\.waitsFor))
        return "\(waiting.count) more \(waiting.count == 1 ? "waits" : "wait") for "
            + (blockers.count == 1 ? blockers.first ?? "" : "other pods") + "."
    }

    /// The summary on one line, or when it doesn't fit, with the waiting pods on a second one (D-11).
    private func summaryLines(_ report: MigrationReport) -> [String] {
        let canMove = Self.canMove(report, name: style.bold(report.project))
        guard let waiting = Self.waiting(report) else { return [canMove] }
        return Self.summary(report).count <= width ? [canMove + " " + waiting] : [canMove, waiting]
    }

    public func text(_ report: MigrationReport) -> String {
        var lines = summaryLines(report)
        guard !report.items.isEmpty else { return lines[0] }
        lines.append("")

        // The pod and its version in one column, the reason and next step in the next. Pods in
        // a block don't print in the column, so they don't widen it.
        let names = report.items.map { [$0.pod, $0.version].compactMap { $0 }.joined(separator: " ") }
        let blocks = Set(blocks(report.items))
        let rowNames = zip(report.items, names).filter { !blocks.contains(Advice($0.0)) }.map(\.1)
        let column = 2 + min((rowNames.isEmpty ? names : rowNames).map(\.count).max() ?? 0, Self.nameWidth) + 2
        let indent = String(repeating: " ", count: column)

        for (status, isWaiting) in MigrationStatus.allCases.flatMap({ $0 == .ready ? [($0, true), ($0, false)] : [($0, false)] }) {
            let items = report.items.enumerated().filter { $0.element.status == status && $0.element.waitsFor.isEmpty != isWaiting }
            guard let label = items.first?.element.label else { continue }
            let title = "\(label) (\(items.count))"
            lines.append(isWaiting ? style.yellow(title) : style.status(status, title))
            for (index, item) in items where !blocks.contains(Advice(item)) {
                var first = "  " + names[index].padding(toLength: column - 2, withPad: " ", startingAt: 0)
                if names[index].count > Self.nameWidth {
                    lines.append("  " + names[index])
                    first = indent
                }
                lines += wrap(Self.details(item), first: first, rest: indent)
                if !item.canMoveNow || verbose {
                    lines += wrap(item.nextStep, first: indent + style.dim("→") + " ", rest: indent + "  ",
                                  firstWidth: column + 2)
                }
            }
            for advice in self.blocks(items.map(\.element)) {
                lines += wrapList(items.filter { Advice($0.element) == advice }.map { names[$0.offset] }, indent: "  ")
                lines += wrap(advice.reason, first: indent, rest: indent)
                lines += wrap(advice.nextStep, first: indent + style.dim("→") + " ", rest: indent + "  ",
                              firstWidth: column + 2)
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Why a pod has its status, or for a waiting pod, what it waits for: that matters first, and
    /// its next step says what to add later.
    private static func details(_ item: MigrationItem) -> String {
        item.waitsFor.isEmpty ? item.reason : "waits for " + MigrationAdvisor.shortList(item.waitsFor)
    }

    /// What a pod is told: pods told the same thing can share a block.
    private struct Advice: Hashable {
        let status: MigrationStatus
        let reason: String
        let nextStep: String

        init(_ item: MigrationItem) {
            status = item.status
            if item.waitsFor.isEmpty {
                reason = item.reason
                nextStep = "For each, " + item.nextStep.prefix(1).lowercased() + item.nextStep.dropFirst()
            } else {
                let names = MigrationAdvisor.shortList(item.waitsFor)
                reason = "each waits for " + names
                nextStep = "Solve \(names) first."
            }
        }
    }

    /// The advice that at least `blockSize` Unknown or waiting pods share, in the order it first
    /// comes up. With --verbose, waiting pods keep their rows, which say what to add later.
    private func blocks(_ items: [MigrationItem]) -> [Advice] {
        let advice = items.filter { $0.status == .unknown || (!$0.waitsFor.isEmpty && !verbose) }.map(Advice.init)
        let counts = Dictionary(advice.map { ($0, 1) }, uniquingKeysWith: +)
        var seen = Set<Advice>()
        return advice.filter { counts[$0, default: 0] >= Self.blockSize && seen.insert($0).inserted }
    }

    /// "A 1.0, B 2.0, C 3.0" over as many lines as it needs, breaking only between pods.
    private func wrapList(_ names: [String], indent: String) -> [String] {
        var lines: [String] = []
        var line = ""
        for (index, name) in names.enumerated() {
            let piece = name + (index < names.count - 1 ? "," : "")
            if !line.isEmpty, indent.count + line.count + 1 + piece.count > width {
                lines.append(indent + line)
                line = ""
            }
            line += (line.isEmpty ? "" : " ") + piece
        }
        lines.append(indent + line)
        return lines
    }

    /// A table to paste into an issue or a pull request (US-05/AC3): the summary in bold,
    /// then one row per pod, with every pod's next step.
    public static func markdown(_ report: MigrationReport) -> String {
        var lines = ["**\(summary(report))**"]
        guard !report.items.isEmpty else { return lines[0] }
        lines += ["", "| Status | Pod | Version | Details | Next step |", "| --- | --- | --- | --- | --- |"]
        for item in report.items {
            let cells = [item.label, "`\(item.pod)`", item.version ?? "", details(item), item.nextStep]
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
        let waitsFor: [String]

        init(_ item: MigrationItem) {
            pod = item.pod
            version = item.version
            status = item.status
            reason = item.reason
            packageURL = item.packageURL
            products = item.products
            nextStep = item.nextStep
            waitsFor = item.waitsFor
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
            try container.encode(waitsFor, forKey: .waitsFor)
        }

        private enum CodingKeys: String, CodingKey {
            case pod, version, status, reason, packageURL, products, nextStep, waitsFor
        }
    }

    /// `text` split into lines of at most `width` columns, at spaces: the first after
    /// `first`, the others after `rest`. `firstWidth` is how many columns `first` takes,
    /// when escape codes make it longer than it looks. A word too long for the column, like a
    /// repository's address, starts further left on a line of its own, so it stays whole.
    private func wrap(_ text: String, first: String, rest: String, firstWidth: Int? = nil) -> [String] {
        // Too little room to wrap usefully: keep it on one line.
        guard width - rest.count >= 30 else { return [first + text] }
        var lines: [String] = []
        var line = ""
        var prefix = first
        var used = firstWidth ?? first.count
        for word in text.split(separator: " ", omittingEmptySubsequences: true) {
            if word.count > width - rest.count {
                let before = prefix + line
                if !before.allSatisfy({ $0 == " " }) { lines.append(before.trimmingTrailingSpaces()) }
                lines.append(String(repeating: " ", count: max(2, width - word.count)) + word)
                prefix = rest
                used = rest.count
                line = ""
                continue
            }
            if !line.isEmpty, used + line.count + 1 + word.count > width {
                lines.append(prefix + line)
                prefix = rest
                used = rest.count
                line = ""
            }
            line += (line.isEmpty ? "" : " ") + word
        }
        if !line.isEmpty || lines.isEmpty { lines.append(prefix + line) }
        return lines
    }
}

// MARK: - The plan (US-11)

extension MigrationRenderer {
    /// `depview migrate --plan`: the summary, the steps to take now, then the pods to solve.
    public func text(_ plan: MigrationPlan, for report: MigrationReport) -> String {
        var lines = summaryLines(report)
        guard !report.items.isEmpty else { return lines[0] }
        lines.append("")
        if plan.steps.isEmpty {
            lines.append("Nothing can move yet.")
        } else {
            lines.append(style.green("✓ Move now (\(Self.count(plan.steps.count, "step")))"))
        }
        let numberWidth = String(plan.steps.count).count
        for (index, step) in plan.steps.enumerated() {
            let number = String(index + 1)
            let start = "  " + String(repeating: " ", count: numberWidth - number.count) + number + ". "
            let indent = String(repeating: " ", count: start.count)
            lines += wrap(Self.title(step), first: start, rest: indent)
            for reason in Self.reasons(step) { lines += wrap(reason, first: indent, rest: indent) }
            for pod in step.pods {
                lines += wrap(pod.nextStep, first: indent + style.dim("→") + " ", rest: indent + "  ",
                              firstWidth: indent.count + 2)
            }
        }
        guard !plan.blockers.isEmpty else { return lines.joined(separator: "\n") }
        lines += ["", style.bold("Then solve (\(plan.blockers.count))")]
        let indent = "    "
        // Three or more pods told the same thing share a block, as in the report (US-05/AC8).
        var printed = Set<String>()
        for blocker in plan.blockers where !printed.contains(blocker.item.pod) {
            let same = plan.blockers.filter { $0.holdsBack == blocker.holdsBack && Advice($0.item) == Advice(blocker.item) }
            let isBlock = blocker.item.status == .unknown && same.count >= Self.blockSize
            let pods = isBlock ? same : [blocker]
            printed.formUnion(pods.map(\.item.pod))
            lines += wrapList(pods.map { Self.name($0.item) }, indent: "  ")
            lines += wrap((isBlock ? "each " : "") + Self.holdsBack(blocker), first: indent, rest: indent)
            lines += wrap("\(blocker.item.label): \(blocker.item.reason)", first: indent, rest: indent)
            lines += wrap(isBlock ? Advice(blocker.item).nextStep : blocker.item.nextStep,
                          first: indent + style.dim("→") + " ", rest: indent + "  ", firstWidth: indent.count + 2)
        }
        return lines.joined(separator: "\n")
    }

    /// The plan as a Markdown checklist, to paste into an issue (US-11/AC6).
    public static func markdown(_ plan: MigrationPlan, for report: MigrationReport) -> String {
        var lines = ["**\(summary(report))**"]
        guard !report.items.isEmpty else { return lines[0] }
        lines += [""] + (plan.steps.isEmpty ? ["Nothing can move yet."] : ["### Move now", ""])
        for step in plan.steps {
            lines.append("- [ ] " + (["**\(title(step))**"] + reasons(step) + (step.pods.count == 1 ? [step.pods[0].nextStep] : []))
                .joined(separator: step.pods.count == 1 ? " · " : " "))
            if step.pods.count > 1 { lines += step.pods.map { "  - \($0.nextStep)" } }
        }
        guard !plan.blockers.isEmpty else { return lines.joined(separator: "\n") }
        lines += ["", "### Then solve", ""]
        for blocker in plan.blockers {
            lines.append("- [ ] " + ["**\(name(blocker.item))**", holdsBack(blocker),
                                     "\(blocker.item.label): \(blocker.item.reason)", blocker.item.nextStep].joined(separator: " · "))
        }
        return lines.joined(separator: "\n")
    }

    /// "Alamofire 5.8.1", or "Move together: Alamofire 5.8.1 and Moya 14.0.0".
    private static func title(_ step: MigrationPlan.Step) -> String {
        (step.pods.count > 1 ? "Move together: " : "") + MigrationAdvisor.list(step.pods.map(name))
    }

    /// Why the step's pods go together, what comes with them, and what to watch out for.
    private static func reasons(_ step: MigrationPlan.Step) -> [String] {
        var reasons: [String] = []
        if !step.shared.isEmpty { reasons.append("They share \(MigrationAdvisor.shortList(step.shared)).") }
        if !step.bringsAlong.isEmpty { reasons.append("Brings along \(MigrationAdvisor.list(step.bringsAlong)).") }
        if !step.staysBehind.isEmpty {
            let names = MigrationAdvisor.shortList(step.staysBehind)
            reasons.append(step.staysBehind.count == 1
                ? "Check first: \(names) stays in CocoaPods, so it could be in the app twice."
                : "Check first: \(names) stay in CocoaPods, so they could be in the app twice.")
        }
        return reasons
    }

    /// "holds back 14 pods", with the pods that move with it.
    private static func holdsBack(_ blocker: MigrationPlan.Blocker) -> String {
        let count = blocker.holdsBack == 0 ? "holds back no other pod" : "holds back " + Self.count(blocker.holdsBack, "pod")
        return blocker.bringsAlong.isEmpty ? count : count + ", brings along " + MigrationAdvisor.list(blocker.bringsAlong)
    }

    private static func name(_ item: MigrationItem) -> String {
        [item.pod, item.version].compactMap { $0 }.joined(separator: " ")
    }

    /// "1 step", "3 steps".
    private static func count(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }
}

private extension String {
    func trimmingTrailingSpaces() -> String {
        String(self[..<(lastIndex { $0 != " " }.map(index(after:)) ?? startIndex)])
    }
}
