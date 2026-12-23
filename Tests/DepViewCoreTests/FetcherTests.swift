import Foundation
import Testing
@testable import DepViewCore

struct FetcherTests {
    private let api = URL(string: "https://api.github.com/repos/acme/LegacyKit")!
    private let raw = URL(string: "https://raw.githubusercontent.com/acme/LegacyKit/HEAD/Package.swift")!

    private func obstacle(_ fetcher: Fetcher, _ url: URL) async -> PodFacts.Obstacle? {
        do {
            _ = try await fetcher.get(url)
            return nil
        } catch {
            return (error as? CheckStopped)?.obstacle
        }
    }

    @Test func onlyGitHubsAPIGetsTheToken() async throws {
        let http = FakeHTTP([api: .ok("{}"), raw: .ok("")])
        let fetcher = Fetcher(client: http, token: "test-token")
        _ = try await fetcher.get(api)
        _ = try await fetcher.get(raw)
        let requests = await http.requests
        #expect(requests.map(\.headers["Authorization"]) == ["Bearer test-token", nil])
    }

    @Test(arguments: [nil, "", " \n"])
    func anEmptyTokenIsNone(token: String?) async throws {
        let http = FakeHTTP([api: .ok("{}")])
        _ = try await Fetcher(client: http, token: token).get(api)
        let requests = await http.requests
        #expect(requests.map(\.headers["Authorization"]) == [nil])
    }

    // US-06/AC4: GitHub's API isn't asked again, but other servers are.
    @Test(arguments: [
        HTTPResponse(status: 403, headers: ["X-RateLimit-Remaining": "0"]),
        HTTPResponse(status: 403, headers: ["Retry-After": "60"]),
        HTTPResponse(status: 429),
    ])
    func rateLimitStopsTheAPI(response: HTTPResponse) async {
        let http = FakeHTTP([api: .response(response), raw: .ok("")])
        let fetcher = Fetcher(client: http)
        #expect(await obstacle(fetcher, api) == .rateLimit(hasToken: false))
        #expect(await obstacle(fetcher, api) == .rateLimit(hasToken: false))
        #expect(await obstacle(fetcher, raw) == nil)
        #expect(await http.requests.count == 2)
    }

    @Test func rejectedTokenSaysSo() async {
        let fetcher = Fetcher(client: FakeHTTP([api: .status(401)]), token: "old")
        #expect(await obstacle(fetcher, api) == .tokenRejected)
    }

    // US-06/AC3
    @Test func offlineStopsEverything() async {
        let http = FakeHTTP([api: .failure(.offline), raw: .ok("")])
        let fetcher = Fetcher(client: http)
        #expect(await obstacle(fetcher, api) == .offline)
        #expect(await obstacle(fetcher, raw) == .offline)
        #expect(await http.requests.count == 1)
    }

    @Test func aServerThatDoesntAnswerIsAskedThreeTimes() async {
        let http = FakeHTTP([raw: .failure(.noAnswer)])
        let fetcher = Fetcher(client: http)
        for _ in 0..<5 {
            #expect(await obstacle(fetcher, raw) == .noAnswer(host: "raw.githubusercontent.com"))
        }
        #expect(await http.requests.count == Fetcher.maxFailures)
    }

    @Test func otherAnswers() async {
        let fetcher = Fetcher(client: FakeHTTP([raw: .status(503), api: .status(404)]))
        #expect(await obstacle(fetcher, raw) == .badAnswer(host: "raw.githubusercontent.com"))
        #expect(await obstacle(fetcher, api) == nil)
    }

    // Pods from one repository ask for the same tags at the same time.
    @Test func theSameAddressIsAskedOnce() async throws {
        let http = FakeHTTP([raw: .ok("package")])
        let fetcher = Fetcher(client: http)
        let answers = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<10 { group.addTask { try await fetcher.get(raw).text } }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(answers == Array(repeating: "package", count: 10))
        #expect(await http.requests.count == 1)
    }

    // MARK: URLSessionHTTPClient, without sending anything

    @Test func aRedirectToAnotherServerDropsTheToken() throws {
        func redirect(to url: String) throws -> String? {
            var request = URLRequest(url: try #require(URL(string: url)))
            request.setValue("Bearer test-token", forHTTPHeaderField: "Authorization")
            return URLSessionHTTPClient.redirected(request, from: api).value(forHTTPHeaderField: "Authorization")
        }
        #expect(try redirect(to: "https://api.github.com/repositories/1") == "Bearer test-token")
        #expect(try redirect(to: "https://example.com/") == nil)
        #expect(try redirect(to: "http://api.github.com/") == nil)
    }

    @Test func connectionErrorsAreOfflineOrNoAnswer() {
        #expect(URLSessionHTTPClient.failure(for: URLError(.notConnectedToInternet)) == .offline)
        #expect(URLSessionHTTPClient.failure(for: URLError(.cannotFindHost)) == .offline)
        #expect(URLSessionHTTPClient.failure(for: URLError(.timedOut)) == .noAnswer)
    }
}
