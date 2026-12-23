import Foundation
import Testing
@testable import DepViewCore

struct CacheTests {
    private let now = Date(timeIntervalSince1970: 1_772_366_400)
    private let kit = PodToCheck(name: "Kit", version: "1.0.0", origin: .publicSpecs)
    private let ready = PodFacts(repositoryURL: "https://github.com/acme/Kit", swiftPackage: .release("1.0.0"), libraries: ["Kit"])

    private func withCache(_ body: (FactsCache) throws -> Void) throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(FactsCache(folder: folder.appendingPathComponent("depview")))
    }

    // US-06/AC5
    @Test func factsLast24Hours() throws {
        try withCache { cache in
            try cache.save(["Kit": ready], for: [kit], now: now)
            #expect(cache.facts(for: [kit], now: now) == ["Kit": ready])
            #expect(cache.facts(for: [kit], now: now.addingTimeInterval(86_399)) == ["Kit": ready])
            #expect(cache.facts(for: [kit], now: now.addingTimeInterval(86_400)).isEmpty)
            // Saved by a clock that ran ahead.
            #expect(cache.facts(for: [kit], now: now.addingTimeInterval(-60)).isEmpty)
        }
    }

    // The facts are about one version from one place.
    @Test func anotherVersionOrSourceIsntCached() throws {
        try withCache { cache in
            try cache.save(["Kit": ready], for: [kit], now: now)
            let fork = PodToCheck.Origin.git(url: "https://github.com/me/Kit.git")
            for pod in [PodToCheck(name: "Kit", version: "1.0.1", origin: .publicSpecs),
                        PodToCheck(name: "Kit", version: "1.0.0", origin: fork),
                        PodToCheck(name: "Kit", version: nil, origin: fork)] {
                #expect(cache.facts(for: [pod], now: now).isEmpty)
            }
        }
    }

    @Test func onlyAnswersAreKept() throws {
        try withCache { cache in
            let pods = ["Offline", "Limited", "Download"].map { PodToCheck(name: $0, version: "1.0.0", origin: .publicSpecs) }
            try cache.save(["Offline": PodFacts(obstacle: .offline), "Limited": PodFacts(obstacle: .rateLimit(hasToken: false)),
                            "Download": PodFacts(obstacle: .download)], for: pods, now: now)
            #expect(cache.facts(for: pods, now: now) == ["Download": PodFacts(obstacle: .download)])
        }
    }

    @Test func savingKeepsOtherPodsAndDropsOldOnes() throws {
        try withCache { cache in
            let other = PodToCheck(name: "Other", version: "2.0.0", origin: .publicSpecs)
            try cache.save(["Kit": ready], for: [kit], now: now)
            try cache.save(["Other": ready], for: [other], now: now.addingTimeInterval(3_600))
            #expect(cache.facts(for: [kit, other], now: now.addingTimeInterval(3_600)).count == 2)
            try cache.save([:], for: [], now: now.addingTimeInterval(86_400))
            #expect(cache.facts(for: [kit, other], now: now.addingTimeInterval(3_600)).keys.sorted() == ["Other"])
        }
    }

    @Test(arguments: ["", "{", #"{"schemaVersion": 0, "pods": {}}"#])
    func aBrokenOrOldFileIsAnEmptyCache(text: String) throws {
        try withCache { cache in
            try FileManager.default.createDirectory(at: cache.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: cache.file)
            #expect(cache.facts(for: [kit], now: now).isEmpty)
            try cache.save(["Kit": ready], for: [kit], now: now)
            #expect(cache.facts(for: [kit], now: now) == ["Kit": ready])
        }
    }
}
