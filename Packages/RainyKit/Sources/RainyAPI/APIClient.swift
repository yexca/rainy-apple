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
    @concurrent // Reading a long list would hold up the main actor.
    public func send<Response>(
        _ endpoint: Endpoint<Response>,
        within limit: Duration? = nil
    ) async throws(APIError) -> Response {
        do {
            let request = try endpoint.request(to: credential.address, token: credential.token)
            return try endpoint.decode(await HTTP.answer(to: request, within: limit).0)
        } catch {
            throw APIError(error)
        }
    }
}
