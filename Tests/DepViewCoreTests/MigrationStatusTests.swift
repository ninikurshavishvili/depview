import Testing
@testable import DepViewCore

struct MigrationStatusTests {
    // D-05: worst status first.
    @Test func casesAreInReportOrder() {
        #expect(MigrationStatus.allCases == [.noSwiftPM, .abandoned, .partial, .local, .unknown, .ready])
    }

    // D-12: every symbol comes with a word.
    @Test func labelsHaveASymbolAndAWord() {
        #expect(MigrationStatus.allCases.map(\.label) == [
            "✗ No SwiftPM", "† Abandoned", "~ Partial", "⌂ Local", "? Unknown", "✓ Ready",
        ])
    }

    // JSON and --fail-on use these, so they can't change (D-07).
    @Test func rawValuesAreStable() {
        #expect(MigrationStatus.allCases.map(\.rawValue) == [
            "no-swiftpm", "abandoned", "partial", "local", "unknown", "ready",
        ])
    }
}
