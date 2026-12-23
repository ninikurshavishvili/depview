import Foundation

/// What depview found out about a pod's repository, for a pod the mapping table doesn't
/// cover. The online checks fill these in; offline there are none, except cached ones.
public struct PodFacts: Codable, Equatable, Sendable {
    /// Whether the repository has a Swift package.
    public enum SwiftPackage: Codable, Equatable, Sendable {
        /// No Package.swift that SwiftPM still opens.
        case none
        /// A Package.swift from this release on.
        case release(String)
        /// A Package.swift on the default branch, but in no release yet.
        case defaultBranchOnly
    }

    /// Why depview couldn't tell whether there's a Swift package.
    public enum Obstacle: Codable, Equatable, Sendable {
        case offline
        /// GitHub's API answers only so many requests an hour, more with a token.
        case rateLimit(hasToken: Bool)
        /// GitHub didn't accept GITHUB_TOKEN.
        case tokenRejected
        /// A server asked depview to slow down.
        case busy(host: String)
        /// A server didn't answer in time.
        case noAnswer(host: String)
        /// A server answered with an error, or something depview can't read.
        case badAnswer(host: String)
        /// The pod isn't from CocoaPods' public specs, so its name stays on this Mac.
        case notPublic
        /// CocoaPods' public specs don't have the pod in this version.
        case noPodspec
        /// The podspec points to a file to download, not a repository.
        case download
        case notOnGitHub
        /// The repository is private, or it's gone.
        case noRepository
    }

    public var repositoryURL: String?
    /// nil when depview couldn't tell; then `obstacle` says why.
    public var swiftPackage: SwiftPackage?
    /// The library products the Package.swift declares, in its order. Empty when depview
    /// can't read any from it.
    public var libraries: [String]
    /// The plugins it declares, which replace pods that are tools, like SwiftLint.
    public var plugins: [String]
    public var isArchived: Bool
    public var lastPush: Date?
    public var obstacle: Obstacle?

    public init(repositoryURL: String? = nil, swiftPackage: SwiftPackage? = nil, libraries: [String] = [], plugins: [String] = [],
                isArchived: Bool = false, lastPush: Date? = nil, obstacle: Obstacle? = nil) {
        self.repositoryURL = repositoryURL
        self.swiftPackage = swiftPackage
        self.libraries = libraries
        self.plugins = plugins
        self.isArchived = isArchived
        self.lastPush = lastPush
        self.obstacle = obstacle
    }
}

extension PodFacts.Obstacle {
    /// The obstacle as the report's reason for Unknown.
    var reason: String {
        switch self {
        case .offline: "Couldn't check it: offline"
        case .rateLimit: "Couldn't check it: GitHub's rate limit"
        case .tokenRejected: "Couldn't check it: GitHub didn't accept GITHUB_TOKEN"
        case .busy(let host): "Couldn't check it: \(host) is limiting requests"
        case .noAnswer(let host): "Couldn't check it: no answer from \(host)"
        case .badAnswer(let host): "Couldn't check it: \(host) answered with an error"
        case .notPublic: "Not from CocoaPods' public specs, so not checked online"
        case .noPodspec: "CocoaPods' public specs don't have this version"
        case .download: "Its podspec points to a download, not a repository"
        case .notOnGitHub: "Its repository isn't on GitHub, so depview didn't check it"
        case .noRepository: "Its repository is private or gone"
        }
    }

    /// What to do about it (D-09). `repository` is the pod's repository as the report shows it.
    func nextStep(repository: String?) -> String {
        switch self {
        case .offline: "Run depview again when you're online."
        case .rateLimit(hasToken: false): "Set GITHUB_TOKEN to a GitHub token, then run depview again."
        case .rateLimit(hasToken: true): "Run depview again in an hour."
        case .tokenRejected: "Set GITHUB_TOKEN to a valid token or unset it, then run depview again."
        case .busy: "Run depview again in a few minutes."
        case .noAnswer, .badAnswer: "Run depview again."
        case .notPublic, .noPodspec, .notOnGitHub:
            "Look for a Package.swift in \(repository ?? "its repository")."
        case .download: "Look for a Swift package on its maker's site."
        case .noRepository: "Look for where it moved, or replace it."
        }
    }
}
