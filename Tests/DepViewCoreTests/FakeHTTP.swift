import Foundation
@testable import DepViewCore

/// Answers from a list instead of the network, and remembers what it was asked. An address
/// that isn't in the list answers 404.
actor FakeHTTP: HTTPClient {
    enum Answer: Sendable {
        case response(HTTPResponse)
        case failure(HTTPFailure)

        static func ok(_ text: String) -> Answer { .response(HTTPResponse(status: 200, body: Data(text.utf8))) }
        static func status(_ status: Int) -> Answer { .response(HTTPResponse(status: status)) }
    }

    struct Request: Sendable {
        let url: URL
        let headers: [String: String]
    }

    private let answers: [URL: Answer]
    private(set) var requests: [Request] = []

    init(_ answers: [URL: Answer]) {
        self.answers = answers
    }

    /// By address as text.
    init(_ answers: [String: Answer]) {
        self.answers = Dictionary(uniqueKeysWithValues: answers.compactMap { text, answer in URL(string: text).map { ($0, answer) } })
    }

    var urls: [String] { requests.map(\.url.absoluteString) }

    func get(_ url: URL, headers: [String: String]) async throws -> HTTPResponse {
        requests.append(Request(url: url, headers: headers))
        switch answers[url] {
        case .response(let response)?: return response
        case .failure(let failure)?: throw failure
        case nil: return HTTPResponse(status: 404)
        }
    }
}
