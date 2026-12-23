import Foundation
import RainyAPI
import RainyModel
import RainyPlayer

/// What the player needs from the server, asked through the API client.
struct AccountServices: PlayerServices {
    let client: APIClient
    /// Before each further try to deliver a play.
    var pauses: [Duration] = [.seconds(2), .seconds(8), .seconds(20)]
    /// Hears of everything the server took that changes how far the listener is.
    var onProgress: @Sendable (ListeningProgress.Change) -> Void = { _ in }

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
            _ = try await client.send(.me, within: Self.limit)
            return .reachable
        } catch {
            // Whatever else answers is not Rainy, but a proxy in front of a server that is down.
            return error.isSignedOut ? .signedOut : .unreachable
        }
    }

    /// The app keeps no downloads.
    func localFile(for track: Track.ID) -> URL? { nil }

    // MARK: Plays

    func reportNowPlaying(_ track: Track.ID) async {
        guard !isReadOnly else { return }
        try? await client.send(.nowPlaying(track, player: Self.name), within: Self.limit)
    }

    func submitPlay(of track: Track.ID, startedAt: Date) async {
        guard !isReadOnly, await !deliverPlay(of: track, startedAt: startedAt) else { return }
        for pause in pauses {
            guard (try? await Task.sleep(for: pause)) != nil else { return }
            // Only the answer may have been lost, and a play that is sent twice counts twice.
            let history = Endpoint.listeningHistory(from: startedAt, to: startedAt + 1)
            guard let plays = try? await client.send(history, within: Self.limit).items else { continue }
            if plays.contains(where: { $0.trackId == track }) { return onProgress(.play) }
            if await deliverPlay(of: track, startedAt: startedAt) { return }
        }
    }

    /// Returns whether that settled it. A play the server refuses will not be welcome later either.
    private func deliverPlay(of track: Track.ID, startedAt: Date) async -> Bool {
        do {
            try await client.send(.scrobble(track, startedAt: startedAt, player: Self.name), within: Self.limit)
            onProgress(.play)
            return true
        } catch {
            switch error {
            case .unreachable, .invalidAnswer, .server(status: 500..., _, _): return false
            case .canceled, .server: return true
            }
        }
    }

    // MARK: Bookmarks

    func bookmark(for track: Track.ID) async throws(ServiceError) -> TimeInterval? {
        let bookmarks = try await send(.bookmarks(of: [track]))
        return bookmarks.first { $0.trackId == track }.map { TimeInterval($0.positionMs) / 1000 }
    }

    func setBookmark(_ position: TimeInterval?, for track: Track.ID) async throws(ServiceError) {
        guard !isReadOnly else { return }
        if let position {
            _ = try await send(.setBookmark(track, positionMs: Int64((position * 1000).rounded())))
        } else {
            try await send(.removeBookmark(track))
        }
        onProgress(.position)
    }

    // MARK: The queue

    func serverQueue() async throws(ServiceError) -> ServerQueue { try await send(.queue) }

    func saveQueue(_ queue: ServerQueueUpdate) async throws(ServiceError) {
        if !isReadOnly { try await send(.saveQueue(queue)) }
    }

    func segments(of track: Track.ID) async throws(ServiceError) -> [TrackSegment] {
        do {
            return try await client.send(.segments(of: track))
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
        do { return try await client.send(endpoint) } catch { throw ServiceError(error) }
    }
}

extension ServiceError {
    init(_ error: APIError) {
        self = if case .server(_, _, let seconds?) = error { .busy(retryAfter: seconds) } else { .failed }
    }
}
