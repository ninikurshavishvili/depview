import Foundation

/// Looks for a Swift package in a GitHub repository. GitHub's API answers only 60 requests an
/// hour without a token, so depview asks it just one thing, whether a repository without a
/// package is archived or inactive. The releases come from the address `git` lists them
/// from, and Package.swift from GitHub's file server; neither counts.
struct GitHubChecks: Sendable {
    let fetcher: Fetcher

    /// The facts for a pod locked at `version`, or for one on a branch or a commit when nil.
    func facts(for repository: GitHubRepository, version: PodVersion?) async throws -> PodFacts {
        let releases = try await releases(of: repository)
        if let (release, manifest) = try await firstPackage(in: Self.candidates(releases, for: version), of: repository) {
            return PodFacts(repositoryURL: repository.url, swiftPackage: .release(release.version.description),
                            libraries: manifest.libraries, plugins: manifest.plugins)
        }
        if let manifest = try await manifest(of: repository, at: "HEAD") {
            return PodFacts(repositoryURL: repository.url, swiftPackage: .defaultBranchOnly, libraries: manifest.libraries, plugins: manifest.plugins)
        }
        let details = try await details(of: repository)
        return PodFacts(repositoryURL: repository.url, swiftPackage: PodFacts.SwiftPackage.none,
                        isArchived: details.archived, lastPush: details.pushedAt)
    }

    // MARK: - Releases

    struct Release: Equatable, Sendable {
        let version: PodVersion
        let tag: String
    }

    /// Every tag SwiftPM takes as a version: "1.2.3", "v1.2.3" or "1.2", oldest first.
    private func releases(of repository: GitHubRepository) async throws -> [Release] {
        guard let url = URL(string: "\(repository.url).git/info/refs?service=git-upload-pack") else { return [] }
        let response = try await fetcher.get(url)
        // GitHub answers 401 for a private repository and for one that doesn't exist.
        guard response.status == 200 else { throw CheckStopped(obstacle: .noRepository) }
        return Self.releases(inRefs: response.text)
    }

    /// Reads the tags in what git's info/refs answers: a line per branch and tag, each with
    /// its commit, like "003d1f2e… refs/tags/1.2.0", and "^{}" after the tag for some.
    static func releases(inRefs text: String) -> [Release] {
        var byVersion: [String: Release] = [:]
        for line in text.split(separator: "\n") {
            guard let range = line.range(of: " refs/tags/"), !line.hasSuffix("^{}") else { continue }
            let tag = String(line[range.upperBound...])
            guard let version = PodVersion(tag.hasPrefix("v") ? String(tag.dropFirst()) : tag),
                  (2...3).contains(version.numbers.count) else { continue }
            // "1.2" and "v1.2.0" are the same release. Keep one, whatever order they're in.
            let numbers = version.numbers + Array(repeating: 0, count: 3 - version.numbers.count)
            let key = numbers.map(String.init).joined(separator: ".") + "-" + (version.prerelease ?? "")
            if let known = byVersion[key], (known.tag.count, known.tag) >= (tag.count, tag) { continue }
            byVersion[key] = Release(version: version, tag: tag)
        }
        return byVersion.values.sorted { $0.version < $1.version }
    }

    /// The releases a pod can move to: its locked one and the ones after it. A prerelease only
    /// counts when it's the locked one. For a pod that follows a branch or a commit, whose
    /// version isn't known, only the newest.
    static func candidates(_ releases: [Release], for version: PodVersion?) -> [Release] {
        let stable = releases.filter { $0.version.prerelease == nil }
        guard let version else { return stable.suffix(1) }
        return releases.filter { $0.version == version || $0.version > version && $0.version.prerelease == nil }
    }

    // MARK: - Package.swift

    /// The first of `releases` with a Swift package. Projects rarely drop theirs, so when the
    /// newest one has it, halving the range finds the first in a few requests. Whatever it
    /// finds does have one.
    private func firstPackage(in releases: [Release], of repository: GitHubRepository) async throws -> (Release, PackageManifest)? {
        guard let oldest = releases.first, let newest = releases.last else { return nil }
        if let manifest = try await manifest(of: repository, at: "refs/tags/\(oldest.tag)") { return (oldest, manifest) }
        guard releases.count > 1, var found = try await manifest(of: repository, at: "refs/tags/\(newest.tag)") else { return nil }
        var without = 0, with = releases.count - 1
        while with - without > 1 {
            let middle = (without + with) / 2
            if let manifest = try await manifest(of: repository, at: "refs/tags/\(releases[middle].tag)") {
                (with, found) = (middle, manifest)
            } else {
                without = middle
            }
        }
        return (releases[with], found)
    }

    private func manifest(of repository: GitHubRepository, at ref: String) async throws -> PackageManifest? {
        let path = ref.split(separator: "/").map { PodspecSource.escaped(String($0)) }.joined(separator: "/")
        guard let url = URL(string: "https://raw.githubusercontent.com/\(repository.owner)/\(repository.name)/\(path)/Package.swift")
        else { return nil }
        let response = try await fetcher.get(url)
        return response.status == 200 ? PackageManifest(response.text) : nil
    }

    // MARK: - Archived or inactive

    private struct Details: Decodable {
        let archived: Bool
        let pushedAt: Date?

        enum CodingKeys: String, CodingKey {
            case archived
            case pushedAt = "pushed_at"
        }
    }

    private func details(of repository: GitHubRepository) async throws -> Details {
        guard let url = URL(string: "https://\(Fetcher.apiHost)/repos/\(repository.owner)/\(repository.name)") else {
            throw CheckStopped(obstacle: .noRepository)
        }
        let response = try await fetcher.get(url)
        guard response.status == 200 else { throw CheckStopped(obstacle: .noRepository) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let details = try? decoder.decode(Details.self, from: response.body) else {
            throw CheckStopped(obstacle: .badAnswer(host: Fetcher.apiHost))
        }
        return details
    }
}
