import Foundation

/// Thrown when a pod can't be checked; the pod becomes Unknown with this reason.
struct CheckStopped: Error, Equatable {
    let obstacle: PodFacts.Obstacle
}

/// Sends every request of a run, and stops asking a server that has said no: after GitHub's
/// rate limit, or without a connection, the pods that are left are Unknown right away
/// instead of each waiting for the same answer (US-06/AC3, AC4).
actor Fetcher {
    static let apiHost = "api.github.com"
    /// A server that doesn't answer this many times isn't asked again.
    static let maxFailures = 3

    private let client: any HTTPClient
    private let token: String?
    private var isOffline = false
    private var stopped: [String: PodFacts.Obstacle] = [:]
    private var failures: [String: Int] = [:]
    /// Requests sent in this run, by address. Pods often share a repository, like Firebase's.
    private var sent: [URL: Task<HTTPResponse, any Error>] = [:]

    init(client: any HTTPClient, token: String? = nil) {
        self.client = client
        // An empty GITHUB_TOKEN is the same as none.
        let trimmed = token?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.token = trimmed.isEmpty ? nil : trimmed
    }

    /// The answer when it's a yes (200) or a no (401, 404); anything else stops the check. The
    /// same address is asked once, unless that failed.
    func get(_ url: URL) async throws -> HTTPResponse {
        if let task = sent[url] { return try await task.value }
        let task = Task { try await send(url) }
        sent[url] = task
        do {
            return try await task.value
        } catch {
            sent[url] = nil
            throw error
        }
    }

    private func send(_ url: URL) async throws -> HTTPResponse {
        let host = url.host ?? ""
        if isOffline { throw CheckStopped(obstacle: .offline) }
        if let obstacle = stopped[host] { throw CheckStopped(obstacle: obstacle) }

        let response: HTTPResponse
        do {
            response = try await client.get(url, headers: headers(for: host))
        } catch HTTPFailure.offline {
            isOffline = true
            throw CheckStopped(obstacle: .offline)
        } catch {
            failures[host, default: 0] += 1
            if failures[host, default: 0] >= Self.maxFailures { stopped[host] = .noAnswer(host: host) }
            throw CheckStopped(obstacle: .noAnswer(host: host))
        }

        if let obstacle = refusal(response, host: host) {
            stopped[host] = obstacle
            throw CheckStopped(obstacle: obstacle)
        }
        guard [200, 401, 404].contains(response.status) else {
            throw CheckStopped(obstacle: .badAnswer(host: host))
        }
        return response
    }

    /// Only GitHub's API gets the token.
    private func headers(for host: String) -> [String: String] {
        guard host == Self.apiHost else { return [:] }
        var headers = ["Accept": "application/vnd.github+json"]
        if let token { headers["Authorization"] = "Bearer \(token)" }
        return headers
    }

    /// An answer that will be the same for every other request to `host`, or nil.
    private func refusal(_ response: HTTPResponse, host: String) -> PodFacts.Obstacle? {
        let isAPI = host == Self.apiHost
        if isAPI, response.status == 401 { return .tokenRejected }
        let isLimited = response.status == 429
            || response.status == 403 && (response.headers["x-ratelimit-remaining"] == "0" || response.headers["retry-after"] != nil)
        guard isLimited else { return nil }
        return isAPI ? .rateLimit(hasToken: token != nil) : .busy(host: host)
    }
}
