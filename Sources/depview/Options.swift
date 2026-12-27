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
            return try SPMLoader(progress: .onStandardError()).load(from: folder)
        case .xcode(let project):
            var loader = XcodeLoader(derivedData: derivedData.map { URL(fileURLWithPath: $0) })
            loader.keepsSubspecs = subspecs
            loader.progress = .onStandardError()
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

extension LoadProgress {
    /// Progress on stderr, so stdout holds only the answer.
    fileprivate static func onStandardError() -> LoadProgress {
        // Commands that have --no-color read it in ColorOptions; ProjectOptions can't see it there.
        let style = Style.automatic(noColor: CommandLine.arguments.contains("--no-color"),
                                    isTerminal: isatty(STDERR_FILENO) == 1,
                                    environment: ProcessInfo.processInfo.environment)
        return LoadProgress(style: style, width: {
            var size = winsize()
            guard ioctl(STDERR_FILENO, TIOCGWINSZ, &size) == 0, size.ws_col > 0 else { return 80 }
            return Int(size.ws_col)
        }, write: { FileHandle.standardError.write(Data($0.utf8)) })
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
