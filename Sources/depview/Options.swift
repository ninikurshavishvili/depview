import ArgumentParser
import DepViewCore
import Foundation

/// The project that every command reads.
struct ProjectOptions: ParsableArguments {
    @Argument(help: "Folder with Package.swift, an .xcodeproj, an .xcworkspace or a Podfile.lock.")
    var path: String = "."

    @Option(help: ArgumentHelp("Xcode projects only: the DerivedData folder, if you built with xcodebuild -derivedDataPath.",
                               valueName: "folder"))
    var derivedData: String?

    @Flag(help: "For pods: show each subspec, like Firebase/Analytics, on its own instead of under its pod.")
    var subspecs = false

    func loadGraph() throws -> DependencyGraph {
        switch try ProjectDetector.detect(URL(fileURLWithPath: path)) {
        case .swiftPackage(let folder):
            return try SPMLoader().load(from: folder)
        case .xcode(let project):
            var loader = XcodeLoader(derivedData: derivedData.map { URL(fileURLWithPath: $0) })
            loader.keepsSubspecs = subspecs
            let (graph, warnings) = try loader.loadWithWarnings(from: project)
            for warning in warnings {
                FileHandle.standardError.write(Data("Warning: \(warning)\n".utf8))
            }
            return graph
        case .cocoaPods(let lockFile):
            return try PodsLoader(keepsSubspecs: subspecs).load(from: lockFile)
        }
    }
}

/// --no-color, for commands that print colored text.
struct ColorOptions: ParsableArguments {
    @Flag(help: "Print without colors. Colors are also off when the output isn't a terminal or NO_COLOR is set.")
    var noColor = false

    var style: Style { style(for: STDOUT_FILENO) }

    /// For messages about the work, which go to stderr.
    var errorStyle: Style { style(for: STDERR_FILENO) }

    private func style(for file: Int32) -> Style {
        .automatic(noColor: noColor,
                   isTerminal: isatty(file) == 1,
                   environment: ProcessInfo.processInfo.environment)
    }
}
