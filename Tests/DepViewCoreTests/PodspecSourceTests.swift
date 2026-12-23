import Foundation
import Testing
@testable import DepViewCore

struct PodspecSourceTests {
    // The CDN's addresses for LegacyKit, in the folder its name's hash gives.
    private static let shard = PodspecSource.shard(of: "LegacyKit")
    private static let podspec = "https://cdn.cocoapods.org/Specs/\(shard.joined(separator: "/"))/LegacyKit/1.4.0/LegacyKit.podspec.json"
    private static let list = "https://cdn.cocoapods.org/all_pods_versions_\(shard.joined(separator: "_")).txt"
    private static let git = #"{"name": "LegacyKit", "source": {"git": "https://github.com/acme/LegacyKit.git", "tag": "1.4.0"}}"#

    private func legacyKit(_ origin: PodToCheck.Origin) -> PodToCheck {
        PodToCheck(name: "LegacyKit", version: "1.4.0", origin: origin)
    }

    // The layout confirmed in T-17.
    @Test func shardIsTheStartOfTheNamesHash() {
        #expect(PodspecSource.shard(of: "Alamofire") == ["d", "a", "2"])
    }

    @Test func podspecOnTheCDNGivesTheRepository() async throws {
        let http = FakeHTTP([Self.podspec: .ok(Self.git)])
        let found = try await PodspecSource(fetcher: Fetcher(client: http)).repository(of: legacyKit(.publicSpecs))
        #expect(found == .git("https://github.com/acme/LegacyKit.git"))
        #expect(await http.urls == [Self.podspec])
    }

    @Test func podspecOnThisMacComesFirst() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let spec = (["trunk", "Specs"] + Self.shard + ["LegacyKit", "1.4.0"]).reduce(folder) { $0.appendingPathComponent($1) }
        try FileManager.default.createDirectory(at: spec, withIntermediateDirectories: true)
        try Data(Self.git.utf8).write(to: spec.appendingPathComponent("LegacyKit.podspec.json"))
        let http = FakeHTTP([String: FakeHTTP.Answer]())
        let source = PodspecSource(fetcher: Fetcher(client: http), specsFolder: folder)
        #expect(try await source.repository(of: legacyKit(.publicSpecs)) == .git("https://github.com/acme/LegacyKit.git"))
        #expect(await http.urls.isEmpty)
    }

    // US-06/AC10
    @Test func podspecWithADownloadHasNoRepository() async throws {
        let http = FakeHTTP([Self.podspec: .ok(#"{"source": {"http": "https://acme.com/LegacyKit.zip"}}"#)])
        let found = try await PodspecSource(fetcher: Fetcher(client: http)).repository(of: legacyKit(.publicSpecs))
        #expect(found == .download)
    }

    // R.swift and Facebook's SDK are files in a GitHub release.
    @Test(arguments: [
        ("https://github.com/acme/LegacyKit/releases/download/v1.4.0/LegacyKit.zip", true),
        ("https://github.com/acme/LegacyKit/archive/1.4.0.tar.gz", true),
        ("https://github.com/acme/downloads", false),
        ("https://example.com/acme/LegacyKit/releases/download/v1.4.0/LegacyKit.zip", false),
    ])
    func aDownloadFromAGitHubReleaseHasARepository(address: String, isFound: Bool) {
        let podspec = Data(#"{"source": {"http": "\#(address)"}}"#.utf8)
        #expect(PodspecSource.repository(in: podspec) == (isFound ? .git("https://github.com/acme/LegacyKit") : .download))
    }

    @Test(arguments: [
        (FakeHTTP.Answer.status(404), PodFacts.Obstacle.noPodspec),
        (.ok("<html>"), .badAnswer(host: "cdn.cocoapods.org")),
    ])
    func unusableAnswersSayWhy(answer: FakeHTTP.Answer, obstacle: PodFacts.Obstacle) async {
        let source = PodspecSource(fetcher: Fetcher(client: FakeHTTP([Self.podspec: answer])))
        await #expect(throws: CheckStopped(obstacle: obstacle)) {
            try await source.repository(of: legacyKit(.publicSpecs))
        }
    }

    // US-06/AC7: a private pod's name isn't in any address depview opens.
    @Test func aPrivatePodsNameStaysOnThisMac() async {
        let http = FakeHTTP([Self.podspec: .ok(Self.git)])
        let source = PodspecSource(fetcher: Fetcher(client: http))
        await #expect(throws: CheckStopped(obstacle: .notPublic)) {
            try await source.repository(of: legacyKit(.notPublic))
        }
        #expect(await http.urls.isEmpty)
    }

    @Test(arguments: ["Other/1.4.0\n", "LegacyKit/1.0.0/1.3.0\n", "LegacyKitPlus/1.4.0\n"])
    func aNameThatIsntInThePublicListIsntSent(list: String) async {
        let http = FakeHTTP([Self.list: .ok(list), Self.podspec: .ok(Self.git)])
        let source = PodspecSource(fetcher: Fetcher(client: http))
        await #expect(throws: CheckStopped(obstacle: .notPublic)) {
            try await source.repository(of: legacyKit(.maybePublicSpecs))
        }
        #expect(await http.urls == [Self.list])
    }

    @Test func aNameInThePublicListIsLookedUp() async throws {
        let http = FakeHTTP([Self.list: .ok("Other/2.0\nLegacyKit/1.0.0/1.4.0\n"), Self.podspec: .ok(Self.git)])
        let found = try await PodspecSource(fetcher: Fetcher(client: http)).repository(of: legacyKit(.maybePublicSpecs))
        #expect(found == .git("https://github.com/acme/LegacyKit.git"))
        #expect(await http.urls == [Self.list, Self.podspec])
    }

    // MARK: PodToCheck and GitHubRepository

    @Test(arguments: [
        ("trunk", PodToCheck.Origin.publicSpecs),
        ("https://github.com/CocoaPods/Specs.git", .publicSpecs),
        ("https://cdn.cocoapods.org/", .publicSpecs),
        ("https://mirrors.tuna.tsinghua.edu.cn/git/CocoaPods/Specs.git", .maybePublicSpecs),
        ("git@github.com:acme/specs.git", .notPublic),
        ("acme", .notPublic),
    ])
    func specRepositories(name: String, origin: PodToCheck.Origin) {
        #expect(PodToCheck.origin(ofSpecRepository: name) == origin)
    }

    // LegacyKit is the one pod in the lock file the table has nothing on: MyLib is local, and
    // FirebaseCore and the others come with Firebase.
    @Test func onlyPodsTheTableDoesntCoverAreChecked() throws {
        let folder = try podsProject("migrate-mixed")
        defer { removePodsProject(folder) }
        let pods = try PodsLoader(keepsSubspecs: true).load(from: folder)
        #expect(MigrationAdvisor(mapping: .forTests).podsToCheck(in: pods) == [legacyKit(.publicSpecs)])
    }

    @Test func whereAPodComesFromDecidesHowItsLookedUp() throws {
        let folder = try podsProject(lockFile: """
            PODS:
              - FromBranch (1.0.0)
              - FromPodspec (1.0.0)
              - FromTeam (1.0.0)
              - NotListed (1.0.0)

            DEPENDENCIES:
              - FromBranch (from `https://github.com/acme/FromBranch.git`, branch `main`)
              - FromPodspec (from `Specs/FromPodspec.podspec`)
              - FromTeam
              - NotListed

            SPEC REPOS:
              "git@github.com:acme/specs.git":
                - FromTeam

            EXTERNAL SOURCES:
              FromBranch:
                :branch: main
                :git: https://github.com/acme/FromBranch.git
              FromPodspec:
                :podspec: Specs/FromPodspec.podspec

            COCOAPODS: 1.15.2
            """)
        defer { removePodsProject(folder) }
        let pods = try PodsLoader(keepsSubspecs: true).load(from: folder)
        #expect(MigrationAdvisor(mapping: .forTests).podsToCheck(in: pods) == [
            PodToCheck(name: "FromBranch", version: nil, origin: .git(url: "https://github.com/acme/FromBranch.git")),
            PodToCheck(name: "FromPodspec", version: "1.0.0", origin: .notPublic),
            PodToCheck(name: "FromTeam", version: "1.0.0", origin: .notPublic),
            PodToCheck(name: "NotListed", version: "1.0.0", origin: .maybePublicSpecs),
        ])
    }

    @Test(arguments: [
        "https://github.com/acme/Legacy.Kit.git", "https://github.com/acme/Legacy.Kit", "http://www.github.com/acme/Legacy.Kit/",
        "git@github.com:acme/Legacy.Kit.git", "ssh://git@github.com/acme/Legacy.Kit.git", "git://github.com/acme/Legacy.Kit.git",
    ])
    func gitHubAddresses(address: String) {
        #expect(GitHubRepository(address)?.url == "https://github.com/acme/Legacy.Kit")
    }

    @Test(arguments: [
        "https://gitlab.com/acme/LegacyKit.git", "https://github.com/acme", "https://github.com/acme/../LegacyKit",
        "https://github.com.example.com/acme/LegacyKit", "https://example.com/github.com/acme/LegacyKit", "../LegacyKit",
    ])
    func otherAddressesArentGitHub(address: String) {
        #expect(GitHubRepository(address) == nil)
    }
}
