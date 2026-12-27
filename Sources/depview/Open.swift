import AppKit
import ArgumentParser
import DepViewCore
import Foundation

struct Open: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Open the dependency graph as a page in your browser, to click through.",
        discussion: """
            The page is one file that works without a network and has no paths from this Mac in it, so \
            you can send it to a teammate. depview keeps it in ~/Library/Caches/depview unless you pass \
            --output.
            """
    )

    @OptionGroup var project: ProjectOptions

    @Option(name: .shortAndLong,
            help: ArgumentHelp("File to write the page to, without opening it.", valueName: "file"),
            completion: .file(extensions: ["html"]))
    var output: String?

    func run() throws {
        let graph = try project.loadGraph()
        let page = PageModel(graph: graph, checks: try checks(forPodsIn: graph))
        let html = try HTMLRenderer().render(page)
        if let output {
            try write(html, to: URL(fileURLWithPath: output), shownAs: output)
            print("Wrote \(output)")
            return
        }
        let file = Self.cachedFile(for: page.project)
        // Without the folder, writing fails below and says so.
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try write(html, to: file, shownAs: file.path)
        try Self.openInBrowser(file)
        print("Opened \(file.path)")
    }

    /// What depview's list and the answers from the last 24 hours say about the pods, or nil
    /// when there are none. Never the network: only `depview migrate` uses that (NFR-02).
    private func checks(forPodsIn graph: DependencyGraph) throws -> PodChecks? {
        guard graph.nodes.values.contains(where: \.isPod) else { return nil }
        let lockFile = try ProjectDetector.podfileLock(for: URL(fileURLWithPath: project.path))
        return PodChecks(pods: try PodsLoader(keepsSubspecs: true).load(from: lockFile), mapping: try MappingTable.bundled()) {
            FactsCache.standard()?.facts(for: $0) ?? [:]
        }
    }

    private func write(_ html: String, to file: URL, shownAs path: String) throws {
        do {
            try html.write(to: file, atomically: true, encoding: .utf8)
        } catch {
            throw DepViewError.cannotWriteFile(path: path)
        }
    }

    /// ~/Library/Caches/depview/MyApp.html: outside the project, which depview never changes,
    /// and still there when the browser reloads the page.
    private static func cachedFile(for project: String) -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let name = project.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return caches.appendingPathComponent("depview").appendingPathComponent(name + ".html")
    }

    /// Opens the page in the app that opens web addresses, which `open` alone wouldn't: many
    /// developers have an editor for .html files. `open` is found through PATH, so the tests
    /// can put their own there.
    private static func openInBrowser(_ file: URL) throws {
        let browser = URL(string: "https://example.com").flatMap(NSWorkspace.shared.urlForApplication(toOpen:))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["open"] + (browser.map { ["-a", $0.path] } ?? []) + [file.path]
        // depview's own error says what to do; open's would only repeat that it failed.
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw DepViewError.cannotOpenPage(path: file.path)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw DepViewError.cannotOpenPage(path: file.path) }
    }
}
