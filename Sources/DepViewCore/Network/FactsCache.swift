import Foundation

/// Keeps what the online checks found for 24 hours, so a second run doesn't ask again
/// (US-06/AC5, NFR-04). A cache that's missing or broken is the same as an empty one.
public struct FactsCache: Sendable {
    public static let maxAge: TimeInterval = 24 * 60 * 60
    /// Goes up when the facts, or how depview finds them, change.
    static let schemaVersion = 1

    let file: URL

    public init(folder: URL) {
        file = folder.appendingPathComponent("pod-facts.json")
    }

    /// ~/Library/Caches/depview.
    public static func standard() -> FactsCache? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            .map { FactsCache(folder: $0.appendingPathComponent("depview")) }
    }

    private struct File: Codable {
        var schemaVersion = FactsCache.schemaVersion
        var pods: [String: Entry] = [:]
    }

    private struct Entry: Codable {
        let checked: Date
        let facts: PodFacts

        /// False for a date in the future too, from a clock that was wrong.
        func isFresh(at now: Date) -> Bool { (0..<FactsCache.maxAge).contains(now.timeIntervalSince(checked)) }
    }

    /// The facts for the pods that were checked in the last 24 hours, by name.
    public func facts(for pods: [PodToCheck], now: Date = Date()) -> [String: PodFacts] {
        let entries = read().pods
        return Dictionary(pods.compactMap { pod in
            guard let entry = entries[pod.cacheKey], entry.isFresh(at: now) else { return nil }
            return (pod.name, entry.facts)
        }, uniquingKeysWith: { first, _ in first })
    }

    /// Adds new facts, and drops what's older than 24 hours. Only answers are kept: a pod that
    /// couldn't be checked is checked again next time.
    public func save(_ facts: [String: PodFacts], for pods: [PodToCheck], now: Date = Date()) throws {
        var file = read()
        file.pods = file.pods.filter { $0.value.isFresh(at: now) }
        for pod in pods {
            guard let facts = facts[pod.name], facts.isAnAnswer else { continue }
            file.pods[pod.cacheKey] = Entry(checked: now, facts: facts)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(file).write(to: self.file, options: .atomic)
    }

    private func read() -> File {
        guard let data = try? Data(contentsOf: file), let file = try? JSONDecoder().decode(File.self, from: data),
              file.schemaVersion == Self.schemaVersion else { return File() }
        return file
    }
}

extension PodFacts {
    /// Whether the check got an answer that holds for a while, unlike "offline".
    var isAnAnswer: Bool {
        switch obstacle {
        case nil: swiftPackage != nil
        case .noPodspec?, .download?, .notOnGitHub?, .noRepository?: true
        case .offline?, .rateLimit?, .tokenRejected?, .busy?, .noAnswer?, .badAnswer?, .notPublic?: false
        }
    }
}
