import Foundation
import RainyAPI
import RainyModel
import RainyPlayer

/// What the player needs from the server, asked through the API client.
struct AccountServices: PlayerServices {
    let client: APIClient
    /// Takes everything that the server has to be told sooner or later.
    let outbox: Outbox

    /// The name in the server's lists of listeners and of apps that played something.
    #if os(macOS)
    static let name = "Rainy for Mac"
    #else
    static let name = "Rainy for iOS"
    #endif

    private static let limit = Duration.seconds(8)

    /// A demo server refuses every change.
    private var isReadOnly: Bool { client.credential.token == nil }

    func checkServer() async -> ServerState {
        do {
            // Not `.status`, which is answered without a session, too.
            _ = try await ask(.me, within: Self.limit)
            return .reachable
        } catch {
            // Whatever else answers is not Rainy, but a proxy in front of a server that is down.
            return error.isSignedOut ? .signedOut : .unreachable
        }
    }

    /// The app keeps no downloads.
    func localFile(for track: Track.ID) -> URL? { nil }
    func localFileIsBroken(_ file: URL, of track: Track.ID) {}

    // MARK: What the listener did

    func reportNowPlaying(_ track: Track.ID) async {
        guard !isReadOnly else { return }
        try? await ask(.nowPlaying(track, player: Self.name), within: Self.limit)
    }

    func submitPlay(of track: Track.ID, startedAt: Date) async { await outbox.add(.play(track), at: startedAt) }

    func bookmark(for track: Track.ID) async throws(ServiceError) -> TimeInterval? {
        await outbox.load()
        if let position = await outbox.position(in: track) { return position }
        let bookmarks = try await send(.bookmarks(of: [track]))
        return bookmarks.first { $0.trackId == track }.map { TimeInterval($0.positionMs) / 1000 }
    }

    func setBookmark(_ position: TimeInterval?, for track: Track.ID) async throws(ServiceError) {
        let milliseconds = position.map { Int64(($0 * 1000).rounded()) }
        await outbox.add(.position(track, milliseconds: milliseconds))
    }

    // MARK: The queue

    func serverQueue() async throws(ServiceError) -> ServerQueue { try await send(.queue) }

    func saveQueue(_ queue: ServerQueueUpdate) async throws(ServiceError) {
        if !isReadOnly { try await send(.saveQueue(queue)) }
    }

    func segments(of track: Track.ID) async throws(ServiceError) -> [TrackSegment] {
        do {
            return try await ask(.segments(of: track))
        } catch .server(_, .notFound, _) {
            return []
        } catch {
            throw ServiceError(error)
        }
    }

    // MARK: Songs

    func songs(like seeds: [Track.ID], excluding: [Track.ID], limit: Int) async throws(ServiceError) -> [Track] {
        try await send(.mix(seeds: seeds, excluding: excluding, limit: limit))
    }

    func loudness(of track: Track.ID) async throws(ServiceError) -> Loudness { try await send(.loudness(of: track)) }

    private func send<Response>(_ endpoint: Endpoint<Response>) async throws(ServiceError) -> Response {
        do { return try await ask(endpoint) } catch { throw ServiceError(error) }
    }

    /// An answer means that the server is there for what waits, too.
    private func ask<Response>(
        _ endpoint: Endpoint<Response>, within limit: Duration? = nil
    ) async throws(APIError) -> Response {
        let answer = try await client.send(endpoint, within: limit)
        await outbox.wake()
        return answer
    }
}

extension ServiceError {
    init(_ error: APIError) {
        self = if case .server(_, _, let seconds?) = error { .busy(retryAfter: seconds) } else { .failed }
    }
}
