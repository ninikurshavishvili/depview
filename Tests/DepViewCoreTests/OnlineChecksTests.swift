import Foundation
import Testing
@testable import DepViewCore

struct OnlineChecksTests {
    private static func pod(_ name: String, _ origin: PodToCheck.Origin? = nil) -> PodToCheck {
        PodToCheck(name: name, version: "1.0.0", origin: origin ?? .git(url: "https://github.com/acme/\(name).git"))
    }

    private static func refs(_ name: String) -> String {
        "https://github.com/acme/\(name).git/info/refs?service=git-upload-pack"
    }

    private static func package(_ name: String) -> String {
        "https://raw.githubusercontent.com/acme/\(name)/refs/tags/1.0.0/Package.swift"
    }

    private static let release = FakeHTTP.Answer.ok("003f1 refs/tags/1.0.0\n0000")
    private static let manifest = FakeHTTP.Answer.ok("// swift-tools-version:5.5\n.library(name: \"Kit\", targets: [])")

    // From the pod's name to its package.
    @Test func followsThePodspecToTheRepository() async {
        let shard = PodspecSource.shard(of: "Kit").joined(separator: "/")
        let http = FakeHTTP([
            "https://cdn.cocoapods.org/Specs/\(shard)/Kit/1.0.0/Kit.podspec.json": .ok(#"{"source": {"git": "https://github.com/acme/Kit.git"}}"#),
            Self.refs("Kit"): Self.release, Self.package("Kit"): Self.manifest,
        ])
        let facts = await OnlineChecks(client: http).facts(for: [Self.pod("Kit", .publicSpecs)])
        #expect(facts == ["Kit": PodFacts(repositoryURL: "https://github.com/acme/Kit", swiftPackage: .release("1.0.0"),
                                          libraries: ["Kit"])])
    }

    // More pods than are checked at the same time, one of which can't be.
    @Test func everyPodGetsFacts() async {
        let names = (1...30).map { "Kit\($0)" }
        var answers: [String: FakeHTTP.Answer] = [:]
        for name in names {
            answers[Self.refs(name)] = Self.release
            answers[Self.package(name)] = Self.manifest
        }
        answers[Self.refs("Kit7")] = .status(500)
        let facts = await OnlineChecks(client: FakeHTTP(answers)).facts(for: names.map { Self.pod($0) })
        #expect(facts.count == 30)
        #expect(facts.filter { $0.value.swiftPackage == .release("1.0.0") }.count == 29)
        #expect(facts["Kit7"] == PodFacts(repositoryURL: "https://github.com/acme/Kit7", obstacle: .badAnswer(host: "github.com")))
    }

    // US-06/AC3: 30 pods, and depview gives up at once instead of trying each.
    @Test func offlineEveryPodSaysSo() async {
        let names = (1...30).map { "Kit\($0)" }
        let http = FakeHTTP(Dictionary(uniqueKeysWithValues: names.map { (Self.refs($0), FakeHTTP.Answer.failure(.offline)) }))
        let facts = await OnlineChecks(client: http).facts(for: names.map { Self.pod($0) })
        #expect(facts.count == 30)
        #expect(facts.values.allSatisfy { $0.obstacle == .offline })
        #expect(await http.requests.count <= OnlineChecks.maxConcurrent)
    }

    // US-06/AC10. A password in an address isn't shown, or sent anywhere.
    @Test(arguments: [
        ("https://gitlab.com/acme/Kit.git", "https://gitlab.com/acme/Kit.git"),
        ("git@git.acme.com:ios/Kit.git", nil),
        ("https://me:secret@git.acme.com/Kit.git", nil),
    ] as [(String, String?)])
    func repositoriesElsewhereArentChecked(address: String, shown: String?) async {
        let http = FakeHTTP([String: FakeHTTP.Answer]())
        let facts = await OnlineChecks(client: http).facts(for: [Self.pod("Kit", .git(url: address))])
        #expect(facts == ["Kit": PodFacts(repositoryURL: shown, obstacle: .notOnGitHub)])
        #expect(await http.requests.isEmpty)
    }

    // D-10. A pod that isn't looked up isn't counted.
    @Test func saysHowManyPodsItChecks() {
        #expect(OnlineChecks.announcement(for: [Self.pod("A"), Self.pod("B"), Self.pod("C", .notPublic),
                                                       Self.pod("D", .git(url: "https://gitlab.com/acme/D.git"))])
                == "Checking 2 pods online (GitHub, CocoaPods CDN). --offline to skip.")
        #expect(OnlineChecks.announcement(for: [Self.pod("A")]) == "Checking 1 pod online (GitHub, CocoaPods CDN). --offline to skip.")
        #expect(OnlineChecks.announcement(for: [Self.pod("C", .notPublic)]) == nil)
        #expect(OnlineChecks.announcement(for: []) == nil)
    }
}
