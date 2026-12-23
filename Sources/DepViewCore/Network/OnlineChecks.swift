import Foundation

/// Looks pods up online: from a pod to its podspec, its repository and its Swift package.
/// Finds facts only; `MigrationAdvisor` decides what they mean.
public struct OnlineChecks: Sendable {
    /// How many pods are checked at the same time.
    static let maxConcurrent = 8

    private let podspecs: PodspecSource
    private let gitHub: GitHubChecks

    /// `token` is GITHUB_TOKEN, if there is one. `specsFolder` is where CocoaPods keeps its
    /// specs on this Mac, ~/.cocoapods/repos.
    public init(client: any HTTPClient, token: String? = nil, specsFolder: URL? = nil) {
        let fetcher = Fetcher(client: client, token: token)
        podspecs = PodspecSource(fetcher: fetcher, specsFolder: specsFolder)
        gitHub = GitHubChecks(fetcher: fetcher)
    }

    /// The line to print before the checks (D-10), or nil when nothing is looked up.
    public static func announcement(for pods: [PodToCheck]) -> String? {
        let count = pods.filter(isLookedUp).count
        guard count > 0 else { return nil }
        return "Checking \(count) \(count == 1 ? "pod" : "pods") online (GitHub, CocoaPods CDN). --offline to skip."
    }

    /// False for a pod whose facts need no network: it isn't public, or isn't on GitHub.
    private static func isLookedUp(_ pod: PodToCheck) -> Bool {
        switch pod.origin {
        case .publicSpecs, .maybePublicSpecs: true
        case .git(let url): GitHubRepository(url) != nil
        case .notPublic: false
        }
    }

    /// The facts for every pod, by name. Never fails: a pod that couldn't be checked has an
    /// obstacle instead (FR-13).
    public func facts(for pods: [PodToCheck]) async -> [String: PodFacts] {
        await withTaskGroup(of: (String, PodFacts).self) { group in
            var facts: [String: PodFacts] = [:]
            var left = pods.makeIterator()
            func startNext() {
                guard let pod = left.next() else { return }
                group.addTask { (pod.name, await check(pod)) }
            }
            for _ in 0..<Self.maxConcurrent { startNext() }
            for await (name, found) in group {
                facts[name] = found
                startNext()
            }
            return facts
        }
    }

    private func check(_ pod: PodToCheck) async -> PodFacts {
        var address: String?
        do {
            if case .git(let url) = pod.origin {
                address = url
            } else {
                guard case .git(let url) = try await podspecs.repository(of: pod) else { return PodFacts(obstacle: .download) }
                address = url
            }
            guard let address, let repository = GitHubRepository(address) else {
                return PodFacts(repositoryURL: Self.webAddress(address), obstacle: .notOnGitHub)
            }
            return try await gitHub.facts(for: repository, version: pod.version.flatMap(PodVersion.init))
        } catch {
            let obstacle = (error as? CheckStopped)?.obstacle ?? .noAnswer(host: "the server")
            return PodFacts(repositoryURL: address.flatMap(GitHubRepository.init)?.url, obstacle: obstacle)
        }
    }

    /// An address the report can show, or nil for one like "git@example.com:kit.git". Never
    /// one with a user name or a password in it.
    private static func webAddress(_ address: String?) -> String? {
        guard let address, let url = URLComponents(string: address), ["https", "http"].contains(url.scheme),
              url.host != nil, url.user == nil, url.password == nil else { return nil }
        return address
    }
}
