import Foundation
import Testing
@testable import DepViewCore

struct MigrationAdvisorTests {
    private func report(_ lockFile: String = "migrate-mixed", table: MappingTable = .forTests) throws -> MigrationReport {
        let folder = try podsProject(lockFile)
        defer { removePodsProject(folder) }
        return MigrationAdvisor(mapping: table).advise(try PodsLoader(keepsSubspecs: true).load(from: folder))
    }

    private func item(_ pod: String, in report: MigrationReport) throws -> MigrationItem {
        try #require(report.items.first { $0.pod == pod })
    }

    // US-05/AC1: every pod gets a status, one line per pod, not per subspec.
    @Test func everyPodGetsAStatus() throws {
        let report = try report()
        #expect(report.project == "MyApp")
        #expect(report.items.map(\.pod) == [
            "Moya",                                                     // Partial
            "MyLib",                                                    // Local
            "LegacyKit",                                                // Unknown
            "Alamofire", "Charts", "Firebase", "FirebaseCore", "FirebaseCrashlytics",
            "GoogleDataTransport", "GoogleUtilities", "nanopb", "PromisesObjC",  // Ready, by name
        ])
        #expect(report.items.map(\.status) == [.partial, .local, .unknown] + Array(repeating: .ready, count: 9))
        #expect(report.readyCount == 9)
    }

    @Test func mappedPodIsReadyFromItsLockedVersion() throws {
        let alamofire = try item("Alamofire", in: report())
        #expect(alamofire == MigrationItem(
            pod: "Alamofire", version: "5.8.1", status: .ready,
            reason: "github.com/Alamofire/Alamofire, product Alamofire",
            packageURL: "https://github.com/Alamofire/Alamofire", products: ["Alamofire"],
            nextStep: "Add github.com/Alamofire/Alamofire, product Alamofire, from 5.8.1."))
    }

    // Charts 3.0.4 is older than the package's first release, 3.0.5, but in the same major version.
    @Test func olderVersionInTheSameMajorIsReadyFromTheFirstRelease() throws {
        let charts = try item("Charts", in: report())
        #expect(charts.status == .ready)
        #expect(charts.nextStep == "Add github.com/danielgindi/Charts, product Charts, from 3.0.5. "
                + "From 5.0.0 the pod and the product are called DGCharts.")
    }

    @Test func packageOnlyAfterAMajorUpdateIsPartial() throws {
        let moya = try item("Moya", in: report())
        #expect(moya.status == .partial)
        #expect(moya.reason == "Swift package from 10.0.0 (major update)")
        #expect(moya.nextStep == "Plan the 9 → 10 upgrade, then add github.com/Moya/Moya, product Moya, from 10.0.0.")
    }

    @Test func pathPodIsLocal() throws {
        let myLib = try item("MyLib", in: report())
        #expect(myLib == MigrationItem(pod: "MyLib", version: nil, status: .local, reason: "../MyLib",
                                       packageURL: nil, products: [], nextStep: "Add a Package.swift to ../MyLib."))
    }

    @Test func podNotInTheTableIsUnknown() throws {
        let legacyKit = try item("LegacyKit", in: report())
        #expect(legacyKit.status == .unknown)
        #expect(legacyKit.reason == "Not in depview's list, and not checked online")
        #expect(legacyKit.nextStep == "Look for a Package.swift in its repository.")
    }

    // US-04/AC4: Firebase/CoreOnly comes in through Firebase/Crashlytics, so only Crashlytics counts.
    @Test func onlyTheSubspecsThePodfileListsCount() throws {
        let firebase = try item("Firebase", in: report())
        #expect(firebase.status == .ready)
        #expect(firebase.products == ["FirebaseCrashlytics"])
        #expect(firebase.nextStep == "Add github.com/firebase/firebase-ios-sdk, product FirebaseCrashlytics, from 10.18.0.")
    }

    // US-05/AC6: FirebaseCore, GoogleUtilities, nanopb and the others come in only through
    // Firebase, so they move with it, through any number of pods in between.
    @Test func podsThatOnlyComeWithReadyPodsAreReady() throws {
        let report = try report()
        for pod in ["FirebaseCore", "FirebaseCrashlytics", "GoogleDataTransport", "GoogleUtilities", "nanopb", "PromisesObjC"] {
            let item = try item(pod, in: report)
            #expect(item.status == .ready, "\(pod)")
            #expect(item.reason == "comes with Firebase", "\(pod)")
            #expect(item.nextStep == "Nothing to add: it comes with Firebase.", "\(pod)")
            #expect(item.packageURL == nil, "\(pod)")
        }
    }

    // When Firebase needs a major update, what it brings in needs it too.
    @Test func podsThatComeWithAPartialPodArePartial() throws {
        let lockFile = try lockFile("migrate-mixed").replacingOccurrences(of: "10.18.0", with: "6.34.0")
        let folder = try podsProject(lockFile: lockFile)
        defer { removePodsProject(folder) }
        let report = MigrationAdvisor(mapping: MappingTable.forTests).advise(try PodsLoader(keepsSubspecs: true).load(from: folder))
        #expect(try item("Firebase", in: report).status == .partial)
        #expect(try item("FirebaseCore", in: report).status == .partial)
        #expect(try item("FirebaseCore", in: report).nextStep == "Nothing to add: it moves with Firebase.")
    }

    // Without an entry for Firebase/Crashlytics, Firebase is Unknown, and so is everything it brings in.
    @Test func podsThatComeWithAnUnknownPodKeepTheirOwnStatus() throws {
        let table = MappingTable(MappingTable.forTests.entries.values.filter { $0.pod != "Firebase/Crashlytics" })
        let report = try report(table: table)
        #expect(try item("Firebase", in: report).status == .unknown)
        #expect(try item("nanopb", in: report).status == .unknown)
    }

    // "comes with" names the pods that bring it in, not the Podfile's pods above them: here
    // Firebase is Unknown, and FirebaseCrashlytics is Ready from its own entry.
    @Test func comesWithNamesThePodsWithTheirOwnAdvice() throws {
        let table = MappingTable(MappingTable.forTests.entries.values.filter { $0.pod != "Firebase/Crashlytics" } + [
            MappingEntry(pod: "FirebaseCrashlytics", packageURL: "https://github.com/firebase/firebase-ios-sdk",
                         products: ["FirebaseCrashlytics"],
                         sourceLink: "https://github.com/firebase/firebase-ios-sdk/blob/7.0.0/Package.swift", minVersion: "7.0.0"),
        ])
        let report = try report(table: table)
        #expect(try item("Firebase", in: report).status == .unknown)
        #expect(try item("FirebaseCrashlytics", in: report).status == .ready)
        #expect(try item("FirebaseCrashlytics", in: report).products == ["FirebaseCrashlytics"])
        for pod in ["GoogleDataTransport", "nanopb"] {
            let item = try item(pod, in: report)
            #expect(item.status == .ready, "\(pod)")
            #expect(item.reason == "comes with FirebaseCrashlytics", "\(pod)")
        }
        #expect(try item("FirebaseCore", in: report).status == .unknown)
    }

    // US-04/AC4: for a pod the Podfile doesn't list, the subspecs other pods list count, the way
    // React Native's RNFB pods bring in Firebase/Crashlytics.
    @Test func forAPodThePodfileDoesntListTheSubspecsOtherPodsListCount() throws {
        let lockFile = """
            PODS:
              - Firebase/CoreOnly (10.18.0):
                - FirebaseCore (= 10.18.0)
              - Firebase/Crashlytics (10.18.0):
                - Firebase/CoreOnly
                - FirebaseCrashlytics (~> 10.18.0)
              - FirebaseCore (10.18.0)
              - FirebaseCrashlytics (10.18.0):
                - FirebaseCore (~> 10.5)
              - RNFBCrashlytics (18.0.0):
                - Firebase/Crashlytics (= 10.18.0)

            DEPENDENCIES:
              - RNFBCrashlytics (from `../node_modules/rnfb`)

            SPEC REPOS:
              trunk:
                - Firebase
                - FirebaseCore
                - FirebaseCrashlytics

            EXTERNAL SOURCES:
              RNFBCrashlytics:
                :path: "../node_modules/rnfb"

            COCOAPODS: 1.15.2

            """
        let folder = try podsProject(lockFile: lockFile)
        defer { removePodsProject(folder) }
        let report = MigrationAdvisor(mapping: MappingTable.forTests).advise(try PodsLoader(keepsSubspecs: true).load(from: folder))
        let firebase = try item("Firebase", in: report)
        #expect(firebase.status == .ready)
        #expect(firebase.products == ["FirebaseCrashlytics"])
        #expect(try item("RNFBCrashlytics", in: report).status == .local)
    }

    // A subspec the table doesn't list makes the pod Unknown; the listed ones still show.
    @Test func subspecTheTableDoesntListIsUnknown() throws {
        let lockFile = try lockFile("migrate-mixed").replacingOccurrences(
            of: "  - Firebase/Crashlytics (~> 10.18)\n",
            with: "  - Firebase/Crashlytics (~> 10.18)\n  - Firebase/DynamicLinks (~> 10.18)\n")
            .replacingOccurrences(of: "  - FirebaseCore (10.18.0):",
                                  with: "  - Firebase/DynamicLinks (10.18.0):\n    - Firebase/CoreOnly\n  - FirebaseCore (10.18.0):")
        let folder = try podsProject(lockFile: lockFile)
        defer { removePodsProject(folder) }
        let report = MigrationAdvisor(mapping: MappingTable.forTests).advise(try PodsLoader(keepsSubspecs: true).load(from: folder))
        let firebase = try item("Firebase", in: report)
        #expect(firebase.status == .unknown)
        #expect(firebase.reason == "depview's list doesn't cover Firebase/DynamicLinks")
        #expect(firebase.products == ["FirebaseCrashlytics"])
        #expect(firebase.nextStep == "Look for Firebase/DynamicLinks in github.com/firebase/firebase-ios-sdk, or keep it in CocoaPods.")
    }

    @Test func subspecWithoutAProductIsPartial() throws {
        let table = MappingTable(Array(MappingTable.forTests.entries.values) + [
            MappingEntry(pod: "LegacyKit", packageURL: "https://github.com/acme/LegacyKit", products: [],
                         sourceLink: "https://github.com/acme/LegacyKit/blob/2.0.0/Package.swift",
                         notes: "Its Swift package leaves out the Objective-C part."),
        ])
        let legacyKit = try item("LegacyKit", in: report(table: table))
        #expect(legacyKit.status == .partial)
        #expect(legacyKit.reason == "No Swift package product for LegacyKit")
        #expect(legacyKit.nextStep == "Keep LegacyKit in CocoaPods until the package has it, or replace it. "
                + "Its Swift package leaves out the Objective-C part.")
    }

    // US-05/AC5's case: every pod is Ready.
    @Test func reportWithOnlyReadyPods() throws {
        let folder = try podsProject(lockFile: """
            PODS:
              - Alamofire (5.8.1)

            DEPENDENCIES:
              - Alamofire (~> 5.8)

            COCOAPODS: 1.15.2
            """)
        defer { removePodsProject(folder) }
        let report = MigrationAdvisor(mapping: MappingTable.forTests).advise(try PodsLoader(keepsSubspecs: true).load(from: folder))
        #expect(report.readyCount == report.items.count)
        #expect(report.items.count == 1)
    }

    // MARK: Waiting for pods that stay in CocoaPods

    /// A report for pods written as "A > B C": A depends on B and C. The Podfile lists `direct`,
    /// and the table has a package for each pod in `mapped`; the others are Unknown.
    private func report(_ pods: [String], direct: [String], mapped: [String]) throws -> MigrationReport {
        var lines = ["PODS:"]
        for pod in pods {
            let parts = pod.components(separatedBy: " > ")
            let children = parts.count > 1 ? parts[1].split(separator: " ") : []
            lines.append("  - \(parts[0]) (1.0.0)" + (children.isEmpty ? "" : ":"))
            lines += children.map { "    - \($0)" }
        }
        lines += ["", "DEPENDENCIES:"] + direct.map { "  - \($0)" } + ["", "COCOAPODS: 1.15.2", ""]
        let folder = try podsProject(lockFile: lines.joined(separator: "\n"))
        defer { removePodsProject(folder) }
        let table = MappingTable(mapped.map {
            MappingEntry(pod: $0, packageURL: "https://github.com/acme/\($0)", products: [$0],
                         sourceLink: "https://github.com/acme/\($0)/blob/1.0.0/Package.swift")
        })
        return MigrationAdvisor(mapping: table).advise(try PodsLoader(keepsSubspecs: true).load(from: folder))
    }

    // US-10/AC1: the way Base32 waits for OneDriveSDK in VLC.
    @Test func aReadyPodWaitsForAPodThatStaysAndNeedsIt() throws {
        let report = try report(["Blocker > Base", "Base", "Free"], direct: ["Blocker", "Free"], mapped: ["Base", "Free"])
        let base = try item("Base", in: report)
        #expect(base.status == .ready)
        #expect(base.waitsFor == ["Blocker"])
        #expect(!base.canMoveNow)
        #expect(base.nextStep == "Solve Blocker first. Then add github.com/acme/Base, product Base, from 1.0.0.")
        #expect(try item("Free", in: report).waitsFor.isEmpty)
        #expect(try item("Free", in: report).canMoveNow)
        #expect(try item("Blocker", in: report).waitsFor.isEmpty)
    }

    // US-10/AC2: through a Ready pod in between, which isn't named.
    @Test func waitingGoesThroughOtherPods() throws {
        let report = try report(["A > B", "B > C", "C"], direct: ["A"], mapped: ["B", "C"])
        #expect(try item("B", in: report).waitsFor == ["A"])
        #expect(try item("C", in: report).waitsFor == ["A"])
    }

    // US-10/AC2: every pod that isn't Ready on the way up, by name, ignoring case.
    @Test func everyBlockerIsNamedInOrder() throws {
        let report = try report(["Zed > beta", "beta > Core", "Alpha > Core", "Core"],
                                direct: ["Zed", "Alpha"], mapped: ["Core"])
        #expect(try item("Core", in: report).waitsFor == ["Alpha", "beta", "Zed"])
    }

    // US-10/AC3: the Podfile lists Base too, but Blocker still brings it in.
    @Test func aPodThePodfileListsWaitsToo() throws {
        let report = try report(["Blocker > Base", "Base"], direct: ["Blocker", "Base"], mapped: ["Base"])
        #expect(try item("Base", in: report).waitsFor == ["Blocker"])
    }

    // US-10/AC2: what comes with a waiting pod waits for the same pod.
    @Test func podsThatComeWithAWaitingPodWaitToo() throws {
        let report = try report(["Blocker > Kit", "Kit > Helper", "Helper"], direct: ["Blocker"], mapped: ["Kit"])
        let helper = try item("Helper", in: report)
        #expect(helper.reason == "comes with Kit")
        #expect(helper.waitsFor == ["Blocker"])
        #expect(helper.nextStep == "Solve Blocker first. Nothing to add: it comes with Kit.")
    }

    // US-10/AC8: the report ends. MigrateCommandTests checks that it's the same on every run.
    @Test func aPodCycleEnds() throws {
        let report = try report(["Blocker > One", "One > Two", "Two > Three", "Three > One"],
                                direct: ["Blocker"], mapped: ["One", "Two", "Three"])
        for pod in ["One", "Two", "Three"] {
            #expect(try item(pod, in: report).waitsFor == ["Blocker"], "\(pod)")
        }
    }

    // MARK: Facts about a repository, for pods the table doesn't cover

    /// 1 March 2026, noon UTC.
    private static let now = Date(timeIntervalSince1970: 1_772_366_400)
    private static let legacyKit = "https://github.com/acme/LegacyKit"

    private func legacyKit(_ facts: PodFacts, table: MappingTable = .forTests) throws -> MigrationItem {
        let folder = try podsProject("migrate-mixed")
        defer { removePodsProject(folder) }
        let advisor = MigrationAdvisor(mapping: table, facts: ["LegacyKit": facts], now: Self.now)
        return try item("LegacyKit", in: advisor.advise(try PodsLoader(keepsSubspecs: true).load(from: folder)))
    }

    @Test func repositoryWithoutAPackageIsNoSwiftPM() throws {
        let item = try legacyKit(PodFacts(repositoryURL: Self.legacyKit, swiftPackage: PodFacts.SwiftPackage.none,
                                          lastPush: Self.now.addingTimeInterval(-86_400 * 30)))
        #expect(item.status == .noSwiftPM)
        #expect(item.reason == "github.com/acme/LegacyKit")
        #expect(item.nextStep == "Ask upstream, use a fork, or replace it. Issues: github.com/acme/LegacyKit/issues")
    }

    @Test func archivedRepositoryWithoutAPackageIsAbandoned() throws {
        let item = try legacyKit(PodFacts(repositoryURL: Self.legacyKit, swiftPackage: PodFacts.SwiftPackage.none,
                                          isArchived: true))
        #expect(item.status == .abandoned)
        #expect(item.reason == "archived on GitHub, no Swift package")
        #expect(item.nextStep == "Replace it.")
    }

    // 24 months before 1 March 2026 is 1 March 2024.
    @Test(arguments: [(1_709_164_800.0, MigrationStatus.abandoned), (1_709_337_600.0, MigrationStatus.noSwiftPM)])
    func repositoryUnchangedFor24MonthsIsAbandoned(lastPush: TimeInterval, status: MigrationStatus) throws {
        let item = try legacyKit(PodFacts(repositoryURL: Self.legacyKit, swiftPackage: PodFacts.SwiftPackage.none,
                                          lastPush: Date(timeIntervalSince1970: lastPush)))
        #expect(item.status == status)
        if status == .abandoned {
            #expect(item.reason == "no changes since 2024-02, no Swift package")
        }
    }

    @Test func packageInARepositoryReleaseIsReady() throws {
        let item = try legacyKit(PodFacts(repositoryURL: Self.legacyKit, swiftPackage: .release("1.2.0"),
                                          libraries: ["LegacyKit", "LegacyKitTesting"]))
        #expect(item.status == .ready)
        #expect(item.products == ["LegacyKit"])
        #expect(item.nextStep == "Add github.com/acme/LegacyKit, product LegacyKit, from 1.4.0.")
    }

    @Test func packageInALaterMajorReleaseIsPartial() throws {
        let item = try legacyKit(PodFacts(repositoryURL: Self.legacyKit, swiftPackage: .release("2.0.0"),
                                          libraries: ["Legacy"]))
        #expect(item.status == .partial)
        #expect(item.nextStep == "Plan the 1 → 2 upgrade, then add github.com/acme/LegacyKit, product Legacy, from 2.0.0.")
    }

    @Test func packageOnlyOnTheDefaultBranchIsPartial() throws {
        let item = try legacyKit(PodFacts(repositoryURL: Self.legacyKit, swiftPackage: .defaultBranchOnly,
                                          libraries: ["LegacyKit"]))
        #expect(item.status == .partial)
        #expect(item.reason == "Swift package only on its default branch, not in a release")
        #expect(item.nextStep == "Ask upstream for a release with it, or add github.com/acme/LegacyKit on a branch.")
    }

    // US-06/AC3, AC4: Unknown, with the reason and what to do about it.
    @Test(arguments: [
        (PodFacts.Obstacle.offline, "Couldn't check it: offline", "Run depview again when you're online."),
        (.rateLimit(hasToken: false), "Couldn't check it: GitHub's rate limit",
         "Set GITHUB_TOKEN to a GitHub token, then run depview again."),
        (.rateLimit(hasToken: true), "Couldn't check it: GitHub's rate limit", "Run depview again in an hour."),
        (.notOnGitHub, "Its repository isn't on GitHub, so depview didn't check it",
         "Look for a Package.swift in github.com/acme/LegacyKit."),
    ])
    func factsThatCouldntBeCheckedAreUnknownWithTheReason(obstacle: PodFacts.Obstacle, reason: String, nextStep: String) throws {
        let item = try legacyKit(PodFacts(repositoryURL: Self.legacyKit, obstacle: obstacle))
        #expect(item.status == .unknown)
        #expect(item.reason == reason)
        #expect(item.nextStep == nextStep)
    }

    // US-06/AC9: several libraries, none named like the pod.
    @Test func severalLibrariesAreListedToChooseFrom() throws {
        let item = try legacyKit(PodFacts(repositoryURL: Self.legacyKit, swiftPackage: .release("1.2.0"),
                                          libraries: ["LegacyCore", "LegacyUI"]))
        #expect(item.status == .ready)
        #expect(item.products.isEmpty)
        #expect(item.reason == "github.com/acme/LegacyKit, several products")
        #expect(item.nextStep == "Add github.com/acme/LegacyKit, from 1.4.0. Pick the products you use: LegacyCore and LegacyUI.")
    }

    // SwiftLint's only library is for building tools on it; the pod's replacement is a plugin.
    @Test func aPackageWithPluginsDoesntGetItsOnlyLibrary() throws {
        let item = try legacyKit(PodFacts(repositoryURL: Self.legacyKit, swiftPackage: .release("1.2.0"),
                                          libraries: ["LegacyFramework"], plugins: ["LegacyPlugin"]))
        #expect(item.status == .ready)
        #expect(item.products.isEmpty)
        #expect(item.nextStep == "Add github.com/acme/LegacyKit, from 1.4.0. Pick the products you use: LegacyFramework and LegacyPlugin.")
    }

    @Test func packageWithoutAReadableLibraryIsUnknown() throws {
        let item = try legacyKit(PodFacts(repositoryURL: Self.legacyKit, swiftPackage: .release("1.2.0")))
        #expect(item.status == .unknown)
        #expect(item.reason == "Has a Package.swift, but no library depview can read in it")
        #expect(item.nextStep == "Look for the product to add in github.com/acme/LegacyKit's Package.swift.")
    }

    @Test(arguments: [
        // A subspec's own library, as in CocoaLumberjack/Swift.
        (["Log/Swift"], ["Log", "LogSwift"], ["LogSwift"], []),
        // No library for the subspec: the pod's, with a note to check it.
        (["Log/Extras"], ["Log", "LogSwift"], ["Log"], ["Check that it includes Log/Extras."]),
        (["Log/Swift", "Log/Extras"], ["Log", "LogSwift"], ["LogSwift", "Log"], ["Check that it includes Log/Extras."]),
        // Names differ only in case, or there's just one library.
        ([], ["log", "LogSwift"], ["log"], []),
        ([], ["Logging"], ["Logging"], []),
    ] as [([String], [String], [String], [String])])
    func choosesProductsOnlyWhenTheyAreClear(subspecs: [String], libraries: [String], products: [String], notes: [String]) {
        var pod = MigrationAdvisor.Pod(name: "Log", node: DependencyNode(id: "Log", name: "Log", version: "1.0.0", url: nil, children: []))
        pod.isDirect = true
        pod.directSubspecs = subspecs
        let choice = MigrationAdvisor.choose(from: libraries, for: pod)
        #expect(choice.products == products)
        #expect(choice.notes == notes)
    }

    // The reviewed table is more reliable than a repository check.
    @Test func theTableWinsOverFacts() throws {
        let table = MappingTable(Array(MappingTable.forTests.entries.values) + [
            MappingEntry(pod: "LegacyKit", packageURL: "https://github.com/acme/LegacyKit-SPM", products: ["LegacyKit"],
                         sourceLink: "https://github.com/acme/LegacyKit-SPM/blob/1.0.0/Package.swift"),
        ])
        let item = try legacyKit(PodFacts(repositoryURL: Self.legacyKit, swiftPackage: PodFacts.SwiftPackage.none),
                                 table: table)
        #expect(item.status == .ready)
        #expect(item.packageURL == "https://github.com/acme/LegacyKit-SPM")
    }

    // MARK: Wording

    @Test(arguments: [
        ("/Users/dev/App/../MyLib", "/Users/dev/App", "../MyLib"),
        ("/Users/dev/App/Modules/Kit", "/Users/dev/App", "Modules/Kit"),
        ("/Users/dev/Shared/Kit", "/Users/dev/App/iOS", "../../Shared/Kit"),
        ("/Users/dev/App", "/Users/dev/App", "."),
        // Foundation writes a temporary folder as /tmp/… or /private/tmp/…, depending on whether it exists.
        ("/private/tmp/x/MyLib", "/tmp/x/App", "../MyLib"),
        ("/tmp/x/MyLib", "/private/tmp/x/App", "../MyLib"),
    ])
    func relativePaths(path: String, base: String, expected: String) {
        #expect(MigrationAdvisor.relativePath(of: path, from: base) == expected)
    }

    @Test func urlsAreShownWithoutTheScheme() {
        #expect(MigrationAdvisor.display("https://github.com/Alamofire/Alamofire.git") == "github.com/Alamofire/Alamofire")
        #expect(MigrationAdvisor.display("https://github.com/Alamofire/Alamofire/") == "github.com/Alamofire/Alamofire")
    }
}
