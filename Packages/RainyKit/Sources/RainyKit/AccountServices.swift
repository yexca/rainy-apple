import Foundation
import RainyAPI
import RainyModel
import RainyPlayer

/// What the player needs from the server, asked through the API client.
struct AccountServices: PlayerServices {
    let client: APIClient
    /// Takes everything that the server has to be told sooner or later.
    let outbox: Outbox
    let downloads: Downloads
    let connection: Connection

    /// The name in the server's lists of listeners and of apps that played something.
    #if os(macOS)
    static let name = "Rainy for Mac"
    #else
    static let name = "Rainy for iOS"
    #endif

    private static let limit = Duration.seconds(8)
    /// For a position that this device knows as well. The player waits for it only a little longer.
    private static let shortLimit = Duration.seconds(3)

    /// A demo server refuses every change.
    private var isReadOnly: Bool { client.credential.token == nil }

    func checkServer() async -> ServerState {
        do {
            // Not `.status`, which is answered without a session, too.
            _ = try await client.send(.me, within: Self.limit)
            // The player asked this, and hears it from here.
            await connection.serverAnswered(tells: false)
            return .reachable
        } catch {
            // Whatever else answers is not Rainy, but a proxy in front of a server that is down.
            return error.isSignedOut ? .signedOut : .unreachable
        }
    }

    func localFile(for track: Track.ID) -> URL? { downloads.file(of: track) }
    func localFileIsBroken(_ file: URL, of track: Track.ID) { downloads.replace(file, of: track) }

    // MARK: What the listener did

    func reportNowPlaying(_ track: Track.ID) async {
        guard !isReadOnly else { return }
        try? await ask(.nowPlaying(track, player: Self.name), within: Self.limit)
    }

    func submitPlay(of track: Track.ID, startedAt: Date) async { await outbox.add(.play(track), at: startedAt) }

    func bookmark(for track: Track.ID) async throws(ServiceError) -> TimeInterval? {
        await outbox.load()
        if let position = await outbox.position(in: track) { return position }
        let known = await outbox.lastPosition(in: track)
        if let known, await connection.isAway { return known }
        let asked = await outbox.answers
        do {
            // Another device may have gone on since.
            let bookmarks = try await ask(.bookmarks(of: [track]), within: known == nil ? nil : Self.shortLimit)
            await outbox.learn(bookmarks, about: [track], asked: asked)
            return bookmarks.first { $0.trackId == track }.map { TimeInterval($0.positionMs) / 1000 }
        } catch {
            if let known { return known }
            throw ServiceError(error)
        }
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
        if let kept = await downloads.kept(.segments(of: track), for: track) { return kept }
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

    func loudness(of track: Track.ID) async throws(ServiceError) -> Loudness {
        let endpoint = Endpoint.loudness(of: track)
        if let kept = await downloads.kept(endpoint, for: track) { return kept }
        do {
            let (loudness, data) = try await client.load(endpoint)
            await connection.serverAnswered()
            await downloads.keep(data, to: endpoint, for: track)
            return loudness
        } catch {
            throw ServiceError(error)
        }
    }

    private func send<Response>(_ endpoint: Endpoint<Response>) async throws(ServiceError) -> Response {
        do { return try await ask(endpoint) } catch { throw ServiceError(error) }
    }

    /// An answer means that the server is there for what waits, too.
    private func ask<Response>(
        _ endpoint: Endpoint<Response>, within limit: Duration? = nil
    ) async throws(APIError) -> Response {
        let answer = try await client.send(endpoint, within: limit)
        await connection.serverAnswered()
        return answer
    }
}

extension ServiceError {
    init(_ error: APIError) {
        self = if case .server(_, _, let seconds?) = error { .busy(retryAfter: seconds) } else { .failed }
    }
}
