/// Whether a pod can move to Swift Package Manager, from `depview migrate`.
/// The cases are in report order, worst first, so `allCases` is the order to print them in.
public enum MigrationStatus: String, CaseIterable, Codable, Sendable {
    /// The pod's repository has no Swift package, and depview knows no other one.
    case noSwiftPM = "no-swiftpm"
    /// No Swift package, and the repository is archived or hasn't changed in 24 months.
    case abandoned
    /// A Swift package exists, but only after a major update, on a branch, or without
    /// every subspec the app uses.
    case partial
    /// A pod from a folder in the app's own repository (`:path` in the Podfile).
    case local
    /// depview couldn't tell, for example because it didn't check online.
    case unknown
    /// The app can add the pod's Swift package now.
    case ready

    /// The status's name in the report, e.g. "No SwiftPM".
    public var title: String {
        switch self {
        case .noSwiftPM: "No SwiftPM"
        case .abandoned: "Abandoned"
        case .partial: "Partial"
        case .local: "Local"
        case .unknown: "Unknown"
        case .ready: "Ready"
        }
    }

    /// A symbol that goes before the title, so the status reads without colour (D-12).
    public var symbol: String {
        switch self {
        case .noSwiftPM: "✗"
        case .abandoned: "†"
        case .partial: "~"
        case .local: "⌂"
        case .unknown: "?"
        case .ready: "✓"
        }
    }

    /// "✓ Ready".
    public var label: String { symbol + " " + title }

    /// Position in the report: 0 for the worst status.
    var rank: Int { Self.allCases.firstIndex(of: self) ?? Self.allCases.count }
}
