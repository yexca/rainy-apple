import Foundation

/// Talks to one server as one account.
public struct APIClient: Sendable {
    public let credential: Credential
    let coverCache: URLCache?

    /// - Parameter coverCache: Keeps the pictures that `cover(_:size:)` loads.
    public init(_ credential: Credential, coverCache: URLCache? = nil) {
        self.credential = credential
        self.coverCache = coverCache
    }

    /// Sends a request and waits for its answer.
    /// - Parameter limit: Gives up after this time in all. Without it, a request ends when the server stays silent for
    ///   30 seconds, or longer where an answer takes its time.
    public func send<Response>(
        _ endpoint: Endpoint<Response>,
        within limit: Duration? = nil
    ) async throws(APIError) -> Response {
        try await load(endpoint, within: limit).answer
    }

    /// Likewise, for somebody who keeps the answer as it came. `Endpoint.read(_:)` reads it again.
    @concurrent // Reading a long list would hold up the main actor.
    public func load<Response>(
        _ endpoint: Endpoint<Response>,
        within limit: Duration? = nil
    ) async throws(APIError) -> (answer: Response, data: Data) {
        do {
            let request = try endpoint.request(to: credential.address, token: credential.token)
            let data = try await HTTP.answer(to: request, within: limit).0
            return (try endpoint.decode(data), data)
        } catch {
            throw APIError(error)
        }
    }
}
