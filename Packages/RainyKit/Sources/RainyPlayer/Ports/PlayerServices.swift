import Foundation
import RainyModel

/// What the player needs from the account it plays for. The app implements it with the API client; tests use a fake.
public protocol PlayerServices: Sendable {
    /// Asks the server who is signed in. Gives up after 8 seconds.
    func checkServer() async -> ServerState

    /// The downloaded original of a track. Asked for every entry of the queue, so it answers from memory.
    @MainActor func localFile(for track: Track.ID) -> URL?
    /// A file that `localFile(for:)` gave cannot be played. The player does not use it again, so what takes its place
    /// needs another name. Called once for each file.
    @MainActor func localFileIsBroken(_ file: URL, of track: Track.ID)

    func reportNowPlaying(_ track: Track.ID) async
    /// Hands over a finished play. `startedAt` is when it began.
    func submitPlay(of track: Track.ID, startedAt: Date) async

    /// Where the listener stopped in a track, in seconds; nil without a bookmark.
    func bookmark(for track: Track.ID) async throws(ServiceError) -> TimeInterval?
    /// Nil removes the bookmark.
    func setBookmark(_ position: TimeInterval?, for track: Track.ID) async throws(ServiceError)

    func serverQueue() async throws(ServiceError) -> ServerQueue
    func saveQueue(_ queue: ServerQueueUpdate) async throws(ServiceError)
    /// The songs a CUE sheet marks in a track; none when the track is gone.
    func segments(of track: Track.ID) async throws(ServiceError) -> [TrackSegment]

    /// Songs to follow `seeds`, newest last. At most 10 seeds, 1,000 exclusions and 50 songs.
    func songs(like seeds: [Track.ID], excluding: [Track.ID], limit: Int) async throws(ServiceError) -> [Track]
    /// Measures the file when the server has not done so yet, which can take a while.
    func loudness(of track: Track.ID) async throws(ServiceError) -> Loudness
}

public enum ServerState: Equatable, Sendable {
    case reachable, unreachable, signedOut
}

public enum ServiceError: Error, Equatable, Sendable {
    /// The server is occupied; ask again after this many seconds.
    case busy(retryAfter: TimeInterval)
    case failed
}
