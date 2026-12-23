import Foundation
import Testing
@testable import DepViewCore

struct GitHubChecksTests {
    private static let refs = "https://github.com/acme/LegacyKit.git/info/refs?service=git-upload-pack"
    private static let api = "https://api.github.com/repos/acme/LegacyKit"
    private static let package = """
        // swift-tools-version:5.5
        import PackageDescription
        let package = Package(name: "LegacyKit", products: [.library(name: "LegacyKit", targets: ["LegacyKit"])])
        """

    private static func raw(_ ref: String) -> String {
        "https://raw.githubusercontent.com/acme/LegacyKit/\(ref)/Package.swift"
    }

    /// GitHub's answer for a repository with `tags`, the first line as the server writes it.
    private static func refs(_ tags: [String]) -> FakeHTTP.Answer {
        .ok("001e# service=git-upload-pack\n0000015bc3ad5e1a HEAD\0multi_ack symref=HEAD:refs/heads/main\n003fc3ad5e1a refs/heads/main\n"
            + tags.map { "003dc3ad5e1a refs/tags/\($0)\n" }.joined() + "0000")
    }

    private func facts(_ http: FakeHTTP, version: String? = "1.4.0") async throws -> PodFacts {
        try await GitHubChecks(fetcher: Fetcher(client: http))
            .facts(for: #require(GitHubRepository("https://github.com/acme/LegacyKit")), version: version.flatMap(PodVersion.init))
    }

    // US-06/AC1, with two requests and none to the API.
    @Test func packageInTheLockedRelease() async throws {
        let http = FakeHTTP([Self.refs: Self.refs(["1.3.0", "1.4.0", "2.0.0"]), Self.raw("refs/tags/1.4.0"): .ok(Self.package)])
        #expect(try await facts(http) == PodFacts(repositoryURL: "https://github.com/acme/LegacyKit",
                                                  swiftPackage: .release("1.4.0"), libraries: ["LegacyKit"]))
        #expect(await http.urls == [Self.refs, Self.raw("refs/tags/1.4.0")])
    }

    // Every first release from the one after the locked version to the newest.
    @Test(arguments: 1...9)
    func firstLaterReleaseWithAPackage(first: Int) async throws {
        var answers = [Self.refs: Self.refs((0...9).map { "v1.\($0 + 4).0" })]
        for minor in first...9 { answers[Self.raw("refs/tags/v1.\(minor + 4).0")] = .ok(Self.package) }
        #expect(try await facts(FakeHTTP(answers)).swiftPackage == .release("1.\(first + 4).0"))
    }

    @Test func packageOnlyOnTheDefaultBranch() async throws {
        let http = FakeHTTP([Self.refs: Self.refs(["1.4.0"]), Self.raw("HEAD"): .ok(Self.package)])
        #expect(try await facts(http).swiftPackage == .defaultBranchOnly)
    }

    // US-06/AC2
    @Test func noPackageAsksWhetherItsArchived() async throws {
        let http = FakeHTTP([Self.refs: Self.refs(["1.4.0"]),
                             Self.api: .ok(#"{"archived": true, "pushed_at": "2021-05-04T03:02:01Z", "name": "LegacyKit"}"#)])
        let facts = try await facts(http)
        #expect(facts.swiftPackage == PodFacts.SwiftPackage.none)
        #expect(facts.isArchived)
        #expect(facts.lastPush == Date(timeIntervalSince1970: 1_620_097_321))
    }

    @Test func privateOrMissingRepository() async {
        await #expect(throws: CheckStopped(obstacle: .noRepository)) {
            try await facts(FakeHTTP([Self.refs: .status(401)]))
        }
    }

    // US-06/AC4: without knowing whether it's archived, depview doesn't pick a status.
    @Test func rateLimitStopsTheCheck() async {
        let http = FakeHTTP([Self.refs: Self.refs(["1.4.0"]),
                             Self.api: .response(HTTPResponse(status: 403, headers: ["x-ratelimit-remaining": "0"]))])
        await #expect(throws: CheckStopped(obstacle: .rateLimit(hasToken: false))) { try await facts(http) }
    }

    // MARK: Releases

    @Test func onlyVersionTagsAreReleases() {
        let text = """
            001e# service=git-upload-pack
            003f1 HEAD
            003f1 refs/heads/9.0.0
            003f1 refs/tags/1.10.0
            003f1 refs/tags/1.10.0^{}
            003f1 refs/tags/v1.9.0
            003f1 refs/tags/1.2
            003f1 refs/tags/v1.2.0
            003f1 refs/tags/2.0.0-beta.1
            003f1 refs/tags/Kit-3.0.0
            003f1 refs/tags/4.0.0.1
            003f1 refs/tags/nightly
            003f1 refs/pull/12/head
            0000
            """
        #expect(GitHubChecks.releases(inRefs: text).map(\.tag) == ["v1.2.0", "v1.9.0", "1.10.0", "2.0.0-beta.1"])
    }

    @Test(arguments: [
        ("1.0.0", ["1.0.0", "1.1.0", "2.0.0"]),
        ("1.0.5", ["1.1.0", "2.0.0"]),
        // The locked prerelease counts, other prereleases don't.
        ("2.0.0-beta.1", ["2.0.0-beta.1", "2.0.0"]),
        ("3.0.0", []),
        (nil, ["2.0.0"]),
    ] as [(String?, [String])])
    func releasesAPodCanMoveTo(version: String?, tags: [String]) throws {
        let text = ["1.0.0", "1.1.0", "2.0.0-beta.1", "2.0.0-beta.2", "2.0.0"].map { "003f1 refs/tags/\($0)" }.joined(separator: "\n")
        let candidates = GitHubChecks.candidates(GitHubChecks.releases(inRefs: text), for: version.flatMap(PodVersion.init))
        #expect(candidates.map(\.tag) == tags)
    }

    // MARK: Package.swift

    // US-06/AC8
    @Test(arguments: [
        "import PackageDescription\nlet package = Package(name: \"Kit\")",
        "// swift-tools-version:3.1\nimport PackageDescription",
        "import PackageDescription\n// swift-tools-version:5.0",
        "",
    ])
    func manifestsSwiftPMNoLongerOpens(text: String) {
        #expect(PackageManifest(text) == nil)
    }

    @Test(arguments: ["// swift-tools-version:4.0", "// swift-tools-version: 6.0", "\n//swift-tools-version:5.9", "// Swift-Tools-Version:5.3;"])
    func manifestsSwiftPMOpens(firstLine: String) {
        #expect(PackageManifest(firstLine + "\nimport PackageDescription")?.libraries == [])
    }

    @Test func librariesAndPluginsInOrder() {
        let manifest = PackageManifest("""
            // swift-tools-version:5.5
            let package = Package(
                name: "Kit",
                products: [
                    .executable(name: "kit", targets: ["kit"]),
                    .library(name: "KitUI", targets: ["KitUI"]),
                    .library(
                        name: "KitCore",
                        type: .dynamic,
                        targets: ["KitCore"]),
                    // .library(name: "KitOld", targets: ["KitOld"]),
                    .library(name: prefix + "Extras", targets: ["Extras"]),
                    .plugin(name: "KitPlugin", targets: ["KitPlugin"]),
                ],
                targets: [.target(name: "KitCore"), .plugin(name: "KitPluginTarget", capability: .buildTool())])
            """)
        #expect(manifest?.libraries == ["KitUI", "KitCore"])
        #expect(manifest?.plugins == ["KitPlugin"])
    }
}
