import Foundation

enum HTTP {
    static let session = makeSession()
    /// The event stream keeps a connection for itself, and a session opens only a few to one server.
    static let eventSession = makeSession()
    /// Files that take minutes do not hold up the requests of a screen.
    static let downloadSession = makeSession()

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        // The server prefers a cookie to the token in the header, so none may be stored or sent.
        configuration.httpCookieStorage = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }

    /// Sends a request and returns the answer if it is a success. With a `limit` it gives up after that time in all;
    /// the request's own timeout only limits the silence between two pieces of the answer.
    static func answer(
        to request: URLRequest,
        within limit: Duration? = nil,
        redirects: Redirects = .refused
    ) async throws -> (Data, HTTPURLResponse) {
        guard let limit else { return try await load(request, redirects: redirects) }
        return try await withThrowingTaskGroup { group in
            group.addTask { try await load(request, redirects: redirects) }
            group.addTask {
                try await Task.sleep(for: limit)
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            // Never nil: two tasks were added.
            return try await group.next()!
        }
    }

    private static func load(_ request: URLRequest, redirects: Redirects) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request, delegate: redirects)
        guard let response = response as? HTTPURLResponse else { throw APIError.invalidAnswer }
        guard 200..<300 ~= response.statusCode else { throw APIError(response, body: data) }
        return (data, response)
    }
}

/// What happens when an answer points somewhere else. A refused redirect is itself the answer.
final class Redirects: NSObject, URLSessionTaskDelegate {
    static let refused = Redirects(followsOnHost: false)
    /// Follows on the same host, but never from an encrypted address to one that is not.
    static let onHost = Redirects(followsOnHost: true)

    private let followsOnHost: Bool

    private init(followsOnHost: Bool) { self.followsOnHost = followsOnHost }

    func follows(from: URL?, to: URL?) -> Bool {
        followsOnHost && from?.host()?.lowercased() == to?.host()?.lowercased()
            && (to?.scheme == "https" || from?.scheme == "http")
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        follows(from: response.url, to: request.url) ? request : nil
    }
}
