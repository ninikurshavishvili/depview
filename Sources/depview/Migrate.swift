import ArgumentParser
import DepViewCore
import Foundation

struct Migrate: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Tell, for each pod, whether it can move to Swift Package Manager, and what to do next.",
        discussion: """
            depview reads Podfile.lock and checks each pod against its own list of pods with a Swift \
            package. A pod that isn't in the list is Unknown. This version doesn't check pods online.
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

    @Flag(help: "Use only Podfile.lock and depview's own list of pods, without the network.")
    var offline = false

    @Flag var format: Format?

    @Flag(help: "Also print the next step for pods that are ready.")
    var verbose = false

    @OptionGroup var color: ColorOptions

    func run() throws {
        let lockFile = try ProjectDetector.podfileLock(for: URL(fileURLWithPath: path))
        let pods = try PodsLoader(keepsSubspecs: true).load(from: lockFile)
        let report = MigrationAdvisor(mapping: try MappingTable.bundled()).advise(pods)
        switch format {
        case .markdown: print(MigrationRenderer.markdown(report))
        case .json: print(try MigrationRenderer.json(report))
        case nil: print(MigrationRenderer(style: color.style, verbose: verbose).text(report))
        }
    }
}
