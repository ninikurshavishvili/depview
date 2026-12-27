import ArgumentParser
import DepViewCore
import Foundation

extension MigrationStatus: ExpressibleByArgument {}

struct Migrate: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Tell, for each pod, whether it can move to Swift Package Manager, and what to do next.",
        discussion: """
            depview reads Podfile.lock and checks each pod against its own list of pods with a Swift \
            package. It looks up the others online, in their podspecs and their GitHub repositories, and \
            keeps the answers for 24 hours. A pod with a Swift package waits when a pod that stays in \
            CocoaPods still needs it. Only the names of public pods and the addresses of their \
            repositories are sent.

            GitHub answers a limited number of requests an hour. Set GITHUB_TOKEN to raise the limit.
            """
    )

    enum Format: String, EnumerableFlag {
        case markdown, json

        static func help(for value: Format) -> ArgumentHelp? {
            switch value {
            case .markdown: "Print the report as a Markdown table, to paste into an issue or a pull request."
            case .json: "Print the report as JSON."
            }
        }
    }

    @Argument(help: "Folder with a Podfile.lock, or the Podfile.lock itself.")
    var path: String = "."

    @Flag(help: "Use only Podfile.lock, depview's own list of pods and earlier answers, without the network.")
    var offline = false

    @Flag(help: "Check every pod again, instead of using answers from the last 24 hours.")
    var refresh = false

    @Option(help: ArgumentHelp("Exit with 1 when a pod has this status, for CI. Give it more than once for several.",
                               valueName: "status"))
    var failOn: [MigrationStatus] = []

    @Flag var format: Format?

    @Flag(help: "Print the order to move in: the pods that can move now, step by step, then the ones to solve.")
    var plan = false

    @Flag(help: "Also print the next step for pods that are ready.")
    var verbose = false

    @OptionGroup var color: ColorOptions

    func validate() throws {
        if offline && refresh {
            throw ValidationError("--refresh checks pods online, so it can't be used with --offline.")
        }
        if plan && format == .json {
            throw ValidationError("""
                --plan prints text or Markdown, so it can't be used with --json.
                Hint: Use --json on its own. It already has waitsFor, what each pod waits for.
                """)
        }
    }

    func run() async throws {
        let lockFile = try ProjectDetector.podfileLock(for: URL(fileURLWithPath: path))
        let pods = try PodsLoader(keepsSubspecs: true).load(from: lockFile)
        var advisor = MigrationAdvisor(mapping: try MappingTable.bundled())
        advisor.facts = await facts(for: advisor.podsToCheck(in: pods))
        let report = advisor.advise(pods)
        let renderer = MigrationRenderer(style: color.style, verbose: verbose)
        switch format {
        case .markdown where plan:
            print(MigrationRenderer.markdown(MigrationPlan(report, graph: pods), for: report))
        case nil where plan:
            print(renderer.text(MigrationPlan(report, graph: pods), for: report))
        case .markdown: print(MigrationRenderer.markdown(report))
        case .json: print(try MigrationRenderer.json(report))
        case nil: print(renderer.text(report))
        }
        try report.check(noPodIs: failOn)
    }

    /// What's known about the pods depview's list doesn't cover: from the last 24 hours, and
    /// for the others online, unless --offline.
    private func facts(for pods: [PodToCheck]) async -> [String: PodFacts] {
        let cache = FactsCache.standard()
        let known = refresh ? [:] : cache?.facts(for: pods) ?? [:]
        let left = pods.filter { known[$0.name] == nil }
        guard !offline, !left.isEmpty else { return known }

        // On stderr, so --json and --markdown print only the report on stdout.
        if let line = OnlineChecks.announcement(for: left) {
            FileHandle.standardError.write(Data((color.errorStyle.dim(line) + "\n\n").utf8))
        }
        let checks = OnlineChecks(
            client: URLSessionHTTPClient(), token: ProcessInfo.processInfo.environment["GITHUB_TOKEN"],
            specsFolder: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cocoapods/repos"))
        let found = await checks.facts(for: left)
        // Without a cache the report is the same; the next run just asks again.
        try? cache?.save(found, for: left)
        return known.merging(found) { _, new in new }
    }
}
