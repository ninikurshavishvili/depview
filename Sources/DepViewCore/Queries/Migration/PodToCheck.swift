import Foundation

/// A pod to look up online, and how to find its repository.
public struct PodToCheck: Equatable, Sendable {
    public enum Origin: Equatable, Sendable {
        /// CocoaPods' public specs, so its podspec says where its repository is.
        case publicSpecs
        /// Maybe the public specs: a mirror of them, or the lock file doesn't say. Its name has
        /// to turn up in the public list before it's sent anywhere.
        case maybePublicSpecs
        /// A git repository the Podfile names.
        case git(url: String)
        /// A private spec repository, or a podspec of the app's own.
        case notPublic
    }

    public let name: String
    /// The locked version, or nil for a pod on a branch or a commit.
    public let version: String?
    public let origin: Origin

    public init(name: String, version: String?, origin: Origin) {
        self.name = name
        self.version = version
        self.origin = origin
    }

    init(_ node: DependencyNode, named name: String) {
        self.name = name
        version = node.isUnreleased ? nil : node.version
        if let url = node.url {
            origin = .git(url: url)
        } else {
            switch node.specOrigin {
            case .repository(let repository)?: origin = Self.origin(ofSpecRepository: repository)
            case .notRecorded?: origin = .maybePublicSpecs
            case .ownSource?, nil: origin = .notPublic
            }
        }
    }

    /// A lock file names CocoaPods' own specs "trunk", or by their GitHub or CDN address.
    static func origin(ofSpecRepository name: String) -> Origin {
        var text = name.lowercased()
        while text.hasSuffix("/") { text.removeLast() }
        if text.hasSuffix(".git") { text.removeLast(4) }
        switch text {
        case "trunk", "https://cdn.cocoapods.org", "https://github.com/cocoapods/specs", "git@github.com:cocoapods/specs":
            return .publicSpecs
        // Mirrors, like the ones in China, keep the end of the address. So could a private one.
        case _ where text.hasSuffix("/cocoapods/specs"): return .maybePublicSpecs
        default: return .notPublic
        }
    }

    /// True when depview has a public address to look the pod up at.
    public var canBeChecked: Bool { origin != .notPublic }

    /// What the cache files the pod's facts under: they depend on the version and the source.
    var cacheKey: String {
        var parts = [name, version ?? "no version"]
        if case .git(let url) = origin { parts.append(url) }
        return parts.joined(separator: " ")
    }
}
