import Foundation

/// One pod in depview's list of pods with a Swift package: where the package is and
/// which product to add. Read from Resources/pod-spm-map.json.
public struct MappingEntry: Codable, Equatable, Sendable {
    /// The pod, or one subspec of it, as the Podfile names it: "Alamofire", "Firebase/Analytics".
    public let pod: String
    /// The Swift package's repository, e.g. "https://github.com/Alamofire/Alamofire".
    public let packageURL: String
    /// The products that replace the pod. Empty when the package has none for it; then
    /// `notes` says why.
    public let products: [String]
    /// The page that shows the Swift package, usually its Package.swift at `minVersion`.
    /// Required: nobody can check an entry without it.
    public let sourceLink: String
    /// The first release with the Swift package, when known.
    public let minVersion: String?
    /// Anything else to know, like a rename.
    public let notes: String?

    public init(pod: String, packageURL: String, products: [String], sourceLink: String,
                minVersion: String? = nil, notes: String? = nil) {
        self.pod = pod
        self.packageURL = packageURL
        self.products = products
        self.sourceLink = sourceLink
        self.minVersion = minVersion
        self.notes = notes
    }
}

/// depview's reviewed list of pods and the Swift packages that replace them (FR-11),
/// so `migrate` can answer for common pods without the network.
public struct MappingTable: Sendable {
    /// Entries by pod name, subspecs included.
    public let entries: [String: MappingEntry]
    /// Pods with an entry for at least one subspec, like Firebase.
    private let podsWithSubspecEntries: Set<String>

    public init(_ entries: [MappingEntry]) {
        self.entries = Dictionary(entries.map { ($0.pod, $0) }, uniquingKeysWith: { first, _ in first })
        podsWithSubspecEntries = Set(entries.compactMap { entry in
            entry.pod.firstIndex(of: "/").map { String(entry.pod[..<$0]) }
        })
    }

    /// The list that ships with depview, compiled into it.
    public static func bundled() throws -> MappingTable {
        try decode(Data(PackageResources.pod_spm_map_json))
    }

    /// Reads a mapping file and checks every entry, so a broken entry fails a test.
    public static func decode(_ data: Data) throws -> MappingTable {
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            throw DepViewError.invalidMappingTable(reason: Self.describe(error))
        }
        var seen = Set<String>()
        for entry in file.pods {
            if let problem = problem(with: entry) {
                throw DepViewError.invalidMappingTable(reason: "\(entry.pod.isEmpty ? "An entry" : entry.pod) \(problem)")
            }
            guard seen.insert(entry.pod).inserted else {
                throw DepViewError.invalidMappingTable(reason: "\(entry.pod) is listed twice")
            }
        }
        return MappingTable(file.pods)
    }

    /// The entry for a pod. A subspec like "Firebase/Analytics" gets its own entry when
    /// there is one. Otherwise it gets its pod's, unless the table lists other subspecs of
    /// that pod: then each subspec is its own product, and this one isn't known.
    public func entry(for pod: String) -> MappingEntry? {
        if let entry = entries[pod] { return entry }
        guard let slash = pod.firstIndex(of: "/") else { return nil }
        let base = String(pod[..<slash])
        return podsWithSubspecEntries.contains(base) ? nil : entries[base]
    }

    private struct File: Decodable {
        let schemaVersion: Int
        let pods: [MappingEntry]
    }

    /// What's wrong with an entry, or nil.
    private static func problem(with entry: MappingEntry) -> String? {
        if entry.pod.isEmpty { return "has no pod name" }
        if !entry.packageURL.hasPrefix("https://") { return "has a packageURL that isn't https" }
        if !entry.sourceLink.hasPrefix("https://") { return "has no https sourceLink to show its Swift package" }
        if entry.products.isEmpty && (entry.notes ?? "").isEmpty { return "has no products and no notes saying why" }
        if let version = entry.minVersion, PodVersion(version) == nil { return "has a minVersion that isn't a version" }
        return nil
    }

    /// "pods[3] has no sourceLink" from a DecodingError, so a broken file says where.
    private static func describe(_ error: Error) -> String {
        func path(_ context: DecodingError.Context) -> String {
            context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
                .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        }
        switch error as? DecodingError {
        case .keyNotFound(let key, let context)?:
            let at = path(context)
            return "\(at.isEmpty ? "the file" : at) has no \(key.stringValue)"
        case .typeMismatch(_, let context)?, .valueNotFound(_, let context)?:
            return "\(path(context)) has the wrong type"
        case .dataCorrupted?:
            return "it isn't valid JSON"
        default:
            return error.localizedDescription
        }
    }
}
