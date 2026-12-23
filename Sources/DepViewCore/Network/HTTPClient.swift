import Foundation

/// An answer from a server, whatever its status code.
public struct HTTPResponse: Equatable, Sendable {
    public let status: Int
    /// By lowercase name.
    public let headers: [String: String]
    public let body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        self.body = body
    }

    var text: String { String(decoding: body, as: UTF8.self) }
}

/// Why there was no answer at all.
public enum HTTPFailure: Error, Equatable, Sendable {
    /// This Mac isn't connected, or can't reach the server.
    case offline
    /// The server took too long, or the connection broke.
    case noAnswer
}

/// Reads public web addresses. A protocol, so tests use a fake and never touch the network.
public protocol HTTPClient: Sendable {
    /// Follows redirects. Throws only `HTTPFailure`; a 404 is an answer.
    func get(_ url: URL, headers: [String: String]) async throws -> HTTPResponse
}

/// The real client. It keeps no cookies, passwords or cache of its own.
public struct URLSessionHTTPClient: HTTPClient {
    private let session: URLSession

    public init(timeout: TimeInterval = 15) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.httpAdditionalHeaders = ["User-Agent": "depview"]
        session = URLSession(configuration: configuration, delegate: RedirectGuard(), delegateQueue: nil)
    }

    public func get(_ url: URL, headers: [String: String]) async throws -> HTTPResponse {
        var request = URLRequest(url: url)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        do {
            let (body, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw HTTPFailure.noAnswer }
            let headers = response.allHeaderFields.compactMap { name, value in
                (name as? String).map { ($0, "\(value)") }
            }
            return HTTPResponse(status: response.statusCode, headers: Dictionary(headers, uniquingKeysWith: { first, _ in first }),
                                body: body)
        } catch let error as URLError {
            throw Self.failure(for: error)
        }
    }

    static func failure(for error: URLError) -> HTTPFailure {
        switch error.code {
        case .notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost,
             .internationalRoamingOff, .dataNotAllowed:
            .offline
        default:
            .noAnswer
        }
    }

    /// The request to follow a redirect with. A token is for the server it was meant for, so
    /// it's dropped when the redirect leads to another one, or away from https.
    static func redirected(_ request: URLRequest, from original: URL?) -> URLRequest {
        guard request.url?.host != original?.host || request.url?.scheme != "https" else { return request }
        var request = request
        request.setValue(nil, forHTTPHeaderField: "Authorization")
        return request
    }

    private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(URLSessionHTTPClient.redirected(request, from: response.url))
        }
    }
}
