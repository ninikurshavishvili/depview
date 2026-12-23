import CryptoKit
import Foundation

/// Finds a pod's repository from its podspec: in the specs CocoaPods keeps on this Mac, or
/// else from CocoaPods' CDN.
struct PodspecSource: Sendable {
    static let cdn = "https://cdn.cocoapods.org"

    let fetcher: Fetcher
    /// Where CocoaPods keeps its specs, ~/.cocoapods/repos, or nil not to look there.
    var specsFolder: URL?

    enum Repository: Equatable, Sendable {
        case git(String)
        /// A zip or another file, like a closed-source SDK.
        case download
    }

    func repository(of pod: PodToCheck) async throws -> Repository {
        guard let version = pod.version, pod.origin != .notPublic else { throw CheckStopped(obstacle: .notPublic) }
        let shard = Self.shard(of: pod.name)
        if let data = localPodspec(pod.name, version: version, shard: shard), let found = Self.repository(in: data) {
            return found
        }
        if pod.origin == .maybePublicSpecs {
            guard try await isPublic(pod.name, version: version, shard: shard) else {
                throw CheckStopped(obstacle: .notPublic)
            }
        }
        let path = (["Specs"] + shard + [pod.name, version, "\(pod.name).podspec.json"]).map(Self.escaped).joined(separator: "/")
        guard let url = URL(string: "\(Self.cdn)/\(path)") else { throw CheckStopped(obstacle: .noPodspec) }
        let response = try await fetcher.get(url)
        guard response.status == 200 else { throw CheckStopped(obstacle: .noPodspec) }
        guard let found = Self.repository(in: response.body) else {
            throw CheckStopped(obstacle: .badAnswer(host: url.host ?? Self.cdn))
        }
        return found
    }

    /// The CDN sorts pods into folders by the first three digits of their name's MD5 hash:
    /// d/a/2 for Alamofire.
    static func shard(of pod: String) -> [String] {
        let hash = Insecure.MD5.hash(data: Data(pod.utf8)).map { String(format: "%02x", $0) }.joined()
        return hash.prefix(3).map(String.init)
    }

    /// Whether CocoaPods' public specs have this version of the pod, without sending its name:
    /// the CDN lists all the pods in a folder, about 25, and only the folder is asked for.
    private func isPublic(_ pod: String, version: String, shard: [String]) async throws -> Bool {
        guard let url = URL(string: "\(Self.cdn)/all_pods_versions_\(shard.joined(separator: "_")).txt") else { return false }
        let response = try await fetcher.get(url)
        guard response.status == 200 else { return false }
        return response.text.split(whereSeparator: \.isNewline).contains { line in
            let parts = line.split(separator: "/")
            return parts.first.map(String.init) == pod && parts.dropFirst().contains(Substring(version))
        }
    }

    /// "trunk" is the CDN's copy, "master" the git repository from before it.
    private func localPodspec(_ pod: String, version: String, shard: [String]) -> Data? {
        guard let specsFolder, ![pod, version].contains(where: { $0.contains("/") || $0 == ".." }) else { return nil }
        for repository in ["trunk", "master"] {
            let parts = [repository, "Specs"] + shard + [pod, version, "\(pod).podspec.json"]
            let file = parts.reduce(specsFolder) { $0.appendingPathComponent($1) }
            if let data = try? Data(contentsOf: file) { return data }
        }
        return nil
    }

    private struct Podspec: Decodable {
        struct Source: Decodable {
            let git: String?
            let http: String?
        }
        let source: Source
    }

    static func repository(in podspec: Data) -> Repository? {
        guard let source = (try? JSONDecoder().decode(Podspec.self, from: podspec))?.source else { return nil }
        if let git = source.git { return .git(git) }
        // A file from a GitHub release, like Facebook's SDK, says which repository it's from.
        if let http = source.http.flatMap(URLComponents.init(string:)), http.host == "github.com" {
            let parts = http.path.split(separator: "/")
            if parts.count > 3, ["releases", "archive"].contains(parts[2]) {
                return .git("https://github.com/\(parts[0])/\(parts[1])")
            }
        }
        return .download
    }

    /// One part of an address's path, with everything but plain characters escaped.
    static func escaped(_ part: String) -> String {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return part.addingPercentEncoding(withAllowedCharacters: plain) ?? part
    }
}
