import Foundation

/// Says what depview is waiting for when `swift` takes longer than two seconds (FR-20, D-15).
///
/// Loaders report to it and never print. The command decides where the text goes: a terminal
/// gets a line that updates in place and disappears before the answer; anything else, like a
/// CI log, gets a line once, and a second one if a download starts after it.
public final class LoadProgress: @unchecked Sendable {
    static let delay: TimeInterval = 2

    private let style: Style
    private let width: @Sendable () -> Int
    private let clock: @Sendable () -> TimeInterval
    private let write: @Sendable (String) -> Void

    // Lines from swift, the timer and the end of the work come from different threads.
    private let lock = NSLock()
    private var project: String?
    private var started: TimeInterval = 0
    private var fetching: [String] = []
    private var isDownloading = false
    private var lastPrinted: String?

    /// - Parameters:
    ///   - style: `.ansi` updates one line in place; `.plain` prints it once, without control characters.
    ///   - width: The terminal's width in columns. The line in place has to fit on one row.
    ///   - clock: Seconds that only go up.
    ///   - write: Prints text as it is, without adding a new line.
    public init(style: Style,
                width: @escaping @Sendable () -> Int = { 80 },
                clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                write: @escaping @Sendable (String) -> Void) {
        self.style = style
        self.width = width
        self.clock = clock
        self.write = write
    }

    /// Shows progress while `body` reads a project's packages, until it's done or depview is
    /// stopped with Ctrl-C.
    func whileReading<Result>(_ project: String, _ body: () throws -> Result) rethrows -> Result {
        begin(project)
        let timer = DispatchSource.makeTimerSource(queue: .global())
        timer.schedule(deadline: .now() + Self.delay, repeating: 1)
        timer.setEventHandler { [self] in update() }
        timer.resume()
        let interruption = Interruption.shared.add({ [self] in end() }, after: {})
        defer {
            timer.cancel()
            end()
            Interruption.shared.remove(interruption)
        }
        return try body()
    }

    func begin(_ project: String) {
        lock.withLock {
            self.project = project
            started = clock()
            fetching = []
            isDownloading = false
            lastPrinted = nil
        }
    }

    /// Takes a line `swift` printed. "Fetching <address>" and "Fetched <address> (1.2s)" tell
    /// which packages are on their way; "from cache" at the end, or a folder as the address, means
    /// nothing is downloaded. Other lines don't matter here.
    func swiftPrinted(_ line: String) {
        let words = line.split(separator: " ")
        // The address isn't always the second word: "Downloading binary artifact <address>".
        guard let address = words.dropFirst().first(where: { $0.contains("/") }) else { return }
        let package = Self.packageName(at: address)
        let isOnThisMac = line.hasSuffix(" from cache") || address.hasPrefix("/")
        lock.withLock {
            switch words[0] {
            case "Fetching", "Downloading":
                fetching.append(package)
                if !isOnThisMac { isDownloading = true }
            case "Updating": fetching.append(package)
            case "Fetched", "Downloaded", "Updated": fetching.removeAll { $0 == package }
            default: break
            }
        }
    }

    /// Prints or updates the line, if it's time for it.
    func update() {
        lock.withLock {
            guard let project else { return }
            let seconds = clock() - started
            guard seconds >= Self.delay else { return }
            if style.isEnabled {
                let line = lineInPlace(for: project, seconds: Int(seconds))
                write(Self.clearLine + style.dim(line))
                lastPrinted = line
            } else {
                let (first, rest) = sentences(for: project)
                let line = "\(first).\(rest)"
                if line != lastPrinted { write(line + "\n") }
                lastPrinted = line
            }
        }
    }

    /// Clears the line in a terminal. Nothing gets printed after this.
    func end() {
        lock.withLock {
            if project != nil && lastPrinted != nil && style.isEnabled { write(Self.clearLine) }
            project = nil
        }
    }

    /// Back to the start of the row, then erase it.
    private static let clearLine = "\r\u{1B}[2K"

    /// "downloading" only once `swift` has said so: a run can also be slow because it compiles
    /// manifests, and for Xcode projects nothing is ever downloaded.
    private func sentences(for project: String) -> (first: String, rest: String) {
        isDownloading
            ? ("Swift is downloading \(Self.printable(project))'s packages", " The first run can take a few minutes.")
            : ("Swift is reading \(Self.printable(project))'s packages", "")
    }

    /// With the seconds and the package after the first sentence, so a narrow terminal cuts
    /// off the part that never changes.
    private func lineInPlace(for project: String, seconds: Int) -> String {
        let (first, rest) = sentences(for: project)
        let details = ["\(seconds) s", fetching.first].compactMap { $0 }.joined(separator: ", ")
        // One column stays free, so the cursor doesn't move to the next row.
        return Self.fit("\(first) (\(details)).\(rest)", in: width() - 1)
    }

    /// The last part of a package's address: "swift-nio" for https://github.com/apple/swift-nio.git.
    private static func packageName(at address: Substring) -> String {
        let name = address.split(whereSeparator: { "/:".contains($0) }).last ?? address
        return printable(String(name.hasSuffix(".git") ? name.dropLast(4) : name))
    }

    /// Names come from folders and manifests; one with control characters could move the cursor.
    private static func printable(_ name: String) -> String {
        String(String.UnicodeScalarView(name.unicodeScalars.filter { $0.properties.generalCategory != .control }))
    }

    /// Cuts text to a number of columns, after a whole word, ending in "…". Counts two columns for anything that
    /// isn't ASCII, because some of it is that wide.
    private static func fit(_ text: String, in width: Int) -> String {
        func columns(_ character: Character) -> Int { character.isASCII ? 1 : 2 }
        guard text.reduce(0, { $0 + columns($1) }) > width else { return text }
        var result = ""
        var used = 1  // for the "…"
        for character in text {
            used += columns(character)
            guard used <= width else { break }
            result.append(character)
        }
        if let lastSpace = result.lastIndex(of: " ") { result = String(result[..<lastSpace]) }
        return result + "…"
    }
}

extension LoadProgress? {
    /// Runs `body`, with progress if there's somewhere to show it.
    func whileReading<Result>(_ project: String, _ body: () throws -> Result) rethrows -> Result {
        guard let self else { return try body() }
        return try self.whileReading(project, body)
    }
}
