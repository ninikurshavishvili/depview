import Foundation
import Testing
@testable import DepViewCore

/// A LoadProgress with a clock the test sets and output it can read, so nothing waits.
private final class ProgressProbe: Sendable {
    let progress: LoadProgress
    private let time: Locked<TimeInterval>
    private let printed: Locked<[String]>

    init(style: Style, width: Int = 200) {
        let time = Locked<TimeInterval>(100)
        let printed = Locked<[String]>([])
        self.time = time
        self.printed = printed
        progress = LoadProgress(style: style, width: { width }, clock: { time.withLock { $0 } },
                                write: { text in printed.withLock { $0.append(text) } })
    }

    /// What it has printed so far, one entry for each write.
    var output: [String] { printed.withLock { $0 } }

    func wait(_ seconds: TimeInterval) {
        time.withLock { $0 += seconds }
        progress.update()
    }
}

struct LoadProgressTests {
    private let clear = "\r\u{1B}[2K"

    @Test(arguments: [Style.plain, .ansi]) func quickRunsPrintNothing(style: Style) {
        let probe = ProgressProbe(style: style)
        probe.progress.begin(.downloading(project: "MyApp"))
        probe.progress.swiftPrinted("Fetching https://github.com/apple/swift-nio.git")
        probe.wait(1.9)
        probe.progress.end()
        #expect(probe.output == [])
    }

    @Test func printsOnceWithoutATerminal() {
        let probe = ProgressProbe(style: .plain)
        probe.progress.begin(.downloading(project: "MyApp"))
        probe.wait(2)
        probe.progress.swiftPrinted("Fetching https://github.com/apple/swift-nio.git")
        probe.wait(1)
        probe.wait(60)
        probe.progress.end()
        #expect(probe.output == ["Swift is downloading MyApp's packages. The first run can take a few minutes.\n"])
    }

    @Test func updatesInPlaceInATerminal() {
        let probe = ProgressProbe(style: .ansi)
        probe.progress.begin(.downloading(project: "MyApp"))
        probe.wait(2)
        probe.progress.swiftPrinted("Fetching https://github.com/apple/swift-nio.git")
        probe.wait(1.5)
        probe.progress.end()
        let rest = " The first run can take a few minutes."
        #expect(probe.output == [
            clear + Style.ansi.dim("Swift is downloading MyApp's packages (2 s)." + rest),
            clear + Style.ansi.dim("Swift is downloading MyApp's packages (3 s, swift-nio)." + rest),
            clear,
        ])
    }

    // Several packages download at once. The one that started first is the one to wait for.
    @Test func showsAPackageThatIsStillOnItsWay() throws {
        let probe = ProgressProbe(style: .ansi)
        probe.progress.begin(.downloading(project: "MyApp"))
        for line in ["Fetching https://github.com/apple/swift-nio.git", "Fetching git@github.com:dev/kit.git",
                     "[1/70889] Fetching swift-nio, kit", "Fetching /Users/dev/Local",
                     "Fetched https://github.com/apple/swift-nio.git (1.25s)", "", "{"] {
            probe.progress.swiftPrinted(line)
        }
        probe.wait(2)
        probe.progress.swiftPrinted("Fetched git@github.com:dev/kit.git from cache (0.51s)")
        probe.wait(1)
        probe.progress.swiftPrinted("Fetched /Users/dev/Local (0.07s)")
        probe.wait(1)
        #expect(probe.output.count == 3)
        #expect(probe.output[0].contains("(2 s, kit)"))
        #expect(probe.output[1].contains("(3 s, Local)"))
        #expect(probe.output[2].contains("(4 s)"))
    }

    // A line that wraps can't be cleared, so it's cut to the terminal's width.
    @Test func fitsOnOneRow() throws {
        let probe = ProgressProbe(style: .ansi, width: 60)
        probe.progress.begin(.downloading(project: "MyApp"))
        probe.wait(2)
        let line = "Swift is downloading MyApp's packages (2 s). The first run…"
        #expect(line.count == 59)
        #expect(probe.output == [clear + Style.ansi.dim(line)])
    }

    @Test func controlCharactersInNamesArentPrinted() {
        let probe = ProgressProbe(style: .plain)
        probe.progress.begin(.reading(project: "My\u{1B}[2JApp\n"))
        probe.wait(2)
        #expect(probe.output == ["Swift is reading the packages My[2JApp uses.\n"])
    }

    @Test func nothingIsPrintedAfterTheEnd() {
        let probe = ProgressProbe(style: .ansi)
        probe.progress.begin(.reading(project: "MyApp"))
        probe.wait(2)
        probe.progress.end()
        probe.wait(1)
        probe.progress.end()
        #expect(probe.output == [clear + Style.ansi.dim("Swift is reading the packages MyApp uses (2 s)."), clear])
    }
}
