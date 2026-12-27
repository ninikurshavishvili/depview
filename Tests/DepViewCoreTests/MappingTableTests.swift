import Foundation
import Testing
@testable import DepViewCore

struct MappingTableTests {
    private func table(_ pods: String) throws -> MappingTable {
        try MappingTable.decode(Data(#"{"schemaVersion": 1, "pods": [\#(pods)]}"#.utf8))
    }

    private let alamofire = #"""
        {"pod": "Alamofire", "packageURL": "https://github.com/Alamofire/Alamofire", "products": ["Alamofire"],
         "sourceLink": "https://github.com/Alamofire/Alamofire/blob/4.8.0/Package.swift", "minVersion": "4.8.0"}
        """#

    // AC1: every field, the optional ones included or left out.
    @Test func readsEveryField() throws {
        let table = try table(alamofire + #"""
            , {"pod": "Charts", "packageURL": "https://github.com/danielgindi/Charts", "products": ["Charts"],
               "sourceLink": "https://github.com/danielgindi/Charts/blob/v3.0.5/Package.swift",
               "notes": "Called DGCharts from 5.0.0."}
            """#)
        #expect(table.entries["Alamofire"] == MappingEntry(
            pod: "Alamofire", packageURL: "https://github.com/Alamofire/Alamofire", products: ["Alamofire"],
            sourceLink: "https://github.com/Alamofire/Alamofire/blob/4.8.0/Package.swift", minVersion: "4.8.0"))
        #expect(table.entries["Charts"]?.minVersion == nil)
        #expect(table.entries["Charts"]?.notes == "Called DGCharts from 5.0.0.")
    }

    // AC2: an entry without proof doesn't load.
    @Test func entryWithoutASourceLinkFails() {
        #expect(throws: DepViewError.invalidMappingTable(reason: "pods[0] has no sourceLink")) {
            try table(#"{"pod": "Alamofire", "packageURL": "https://github.com/Alamofire/Alamofire", "products": ["Alamofire"]}"#)
        }
    }

    @Test(arguments: [
        (#""products": ["Alamofire"], "sourceLink": """#, "Alamofire has no https sourceLink to show its Swift package"),
        (#""products": ["Alamofire"], "sourceLink": "http://example.com""#, "Alamofire has no https sourceLink to show its Swift package"),
        (#""products": [], "sourceLink": "https://example.com""#, "Alamofire has no products and no notes saying why"),
        (#""products": ["Alamofire"], "sourceLink": "https://example.com", "minVersion": "main""#,
         "Alamofire has a minVersion that isn't a version"),
    ])
    func brokenEntriesFail(fields: String, reason: String) {
        let entry = #"{"pod": "Alamofire", "packageURL": "https://github.com/Alamofire/Alamofire", \#(fields)}"#
        #expect(throws: DepViewError.invalidMappingTable(reason: reason)) {
            try table(entry)
        }
    }

    @Test func entryWithoutProductsNeedsNotes() throws {
        let table = try table(#"""
            {"pod": "Firebase/DynamicLinks", "packageURL": "https://github.com/firebase/firebase-ios-sdk", "products": [],
             "sourceLink": "https://example.com", "notes": "No product for it."}
            """#)
        #expect(table.entries["Firebase/DynamicLinks"]?.products == [])
    }

    @Test func podListedTwiceFails() {
        #expect(throws: DepViewError.invalidMappingTable(reason: "Alamofire is listed twice")) {
            try table(alamofire + ", " + alamofire)
        }
    }

    @Test func notJSONFails() {
        #expect(throws: DepViewError.invalidMappingTable(reason: "it isn't valid JSON")) {
            try MappingTable.decode(Data("pods:".utf8))
        }
    }

    // AC3: a subspec has its own entry when it's listed. It falls back to its pod's only
    // when no subspec of that pod is listed: Firebase's entry is its default subspec, not
    // every subspec.
    @Test func subspecUsesItsOwnEntryFirst() throws {
        let table = try table(#"""
            {"pod": "Firebase", "packageURL": "https://github.com/firebase/firebase-ios-sdk",
             "products": ["FirebaseAnalytics"], "sourceLink": "https://github.com/firebase/firebase-ios-sdk/blob/7.0.0/Package.swift"},
            {"pod": "Firebase/Analytics", "packageURL": "https://github.com/firebase/firebase-ios-sdk",
             "products": ["FirebaseAnalytics"], "sourceLink": "https://github.com/firebase/firebase-ios-sdk/blob/7.0.0/Package.swift"},
            {"pod": "RxSwift", "packageURL": "https://github.com/ReactiveX/RxSwift", "products": ["RxSwift"],
             "sourceLink": "https://github.com/ReactiveX/RxSwift/blob/4.0.0/Package.swift"}
            """#)
        #expect(table.entry(for: "Firebase/Analytics")?.products == ["FirebaseAnalytics"])
        #expect(table.entry(for: "Firebase/Crashlytics") == nil)
        #expect(table.entry(for: "Firebase")?.products == ["FirebaseAnalytics"])
        #expect(table.entry(for: "RxSwift/Core")?.products == ["RxSwift"])
        #expect(table.entry(for: "Alamofire") == nil)
    }

    @Test func bundledTableLoads() throws {
        _ = try MappingTable.bundled()
    }

    // So a new entry goes in one obvious place, and a review shows it alone.
    @Test func bundledEntriesAreSortedByPod() throws {
        let pods = try MappingTable.bundled().entries.keys.sorted { $0.lowercased() < $1.lowercased() }
        let listed = try Self.bundledPodsInFileOrder()
        #expect(listed == pods)
    }

    // Each entry is proof that a Swift package exists, so it links to a Package.swift on
    // GitHub, at the release minVersion names when there is one.
    @Test func bundledSourceLinksShowAPackageSwift() throws {
        for entry in try MappingTable.bundled().entries.values {
            #expect(entry.sourceLink.hasPrefix("https://github.com/"), "\(entry.pod)")
            #expect(entry.sourceLink.hasSuffix("/Package.swift"), "\(entry.pod)")
            if let version = entry.minVersion {
                #expect(entry.sourceLink.contains("/blob/\(version)/") || entry.sourceLink.contains("/blob/v\(version)/"),
                        "\(entry.pod): sourceLink isn't at \(version)")
            }
        }
    }

    // Common pods, in the shapes the table has to handle.
    @Test(arguments: [
        ("Alamofire", "https://github.com/Alamofire/Alamofire", ["Alamofire"]),
        ("lottie-ios", "https://github.com/airbnb/lottie-ios", ["Lottie"]),
        ("Charts", "https://github.com/danielgindi/Charts", ["Charts"]),
        // RxCocoa has no repository of its own; it's a product of the RxSwift package.
        ("RxCocoa", "https://github.com/ReactiveX/RxSwift", ["RxCocoa"]),
        ("PromisesObjC", "https://github.com/google/promises", ["FBLPromises"]),
        ("Firebase/Crashlytics", "https://github.com/firebase/firebase-ios-sdk", ["FirebaseCrashlytics"]),
        // The subspecs whose product has another name, or came after 7.0.0 (T-37).
        ("Firebase/Functions", "https://github.com/firebase/firebase-ios-sdk", ["FirebaseFunctions"]),
        ("Firebase/Performance", "https://github.com/firebase/firebase-ios-sdk", ["FirebasePerformance"]),
        ("Firebase/InAppMessaging", "https://github.com/firebase/firebase-ios-sdk", ["FirebaseInAppMessaging-Beta"]),
        ("Firebase/AppDistribution", "https://github.com/firebase/firebase-ios-sdk", ["FirebaseAppDistribution-Beta"]),
        // Core is Firebase's default subspec, and it brings in FirebaseAnalytics.
        ("Firebase", "https://github.com/firebase/firebase-ios-sdk", ["FirebaseAnalytics"]),
    ])
    func bundledEntries(pod: String, url: String, products: [String]) throws {
        let entry = try #require(try MappingTable.bundled().entry(for: pod))
        #expect(entry.packageURL == url)
        #expect(entry.products == products)
    }

    // ABTesting and MLVision have no product, and CoreOnly has one only from 12.0.0, so they stay
    // out of the list, and Unknown.
    @Test(arguments: ["Firebase/ABTesting", "Firebase/CoreOnly", "Firebase/MLVision"])
    func firebaseSubspecsWithoutAProductArentListed(pod: String) throws {
        let entry = try MappingTable.bundled().entry(for: pod)
        #expect(entry == nil)
    }

    private static func bundledPodsInFileOrder() throws -> [String] {
        let json = try JSONSerialization.jsonObject(with: Data(PackageResources.pod_spm_map_json)) as? [String: Any]
        let pods = try #require(json?["pods"] as? [[String: Any]])
        return pods.compactMap { $0["pod"] as? String }
    }
}
