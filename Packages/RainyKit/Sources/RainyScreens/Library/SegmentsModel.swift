import Observation
import RainyAPI
import RainyModel
import RainyPlayer

/// The songs inside one file.
@MainActor @Observable
public final class SegmentsModel {
    public let track: Track
    public let loader = Loader<[TrackSegment]>()

    public init(_ track: Track) { self.track = track }

    public func load(from account: Account) async {
        await loader.update(to: account.version) { [track] () async throws(APIError) in
            try await account.send(.segments(of: track.id))
        }
    }

    /// Whether the player is at this song, playing or paused.
    public func isCurrent(_ segment: TrackSegment, in player: PlayerStore) -> Bool {
        guard let current = player.current, current.track?.id == track.id else { return false }
        return current.segment?.position == segment.position
    }

    /// Plays all songs in their order, from this one. The one the player is at is paused, or goes on.
    public func toggle(_ segment: TrackSegment, with account: Account) {
        guard !isCurrent(segment, in: account.player) else { return account.player.togglePlayPause() }
        account.play(entries, from: loader.value?.firstIndex { $0.position == segment.position })
    }

    public func playAll(with account: Account) { account.play(entries) }
    public func addToQueue(with account: Account) { account.addToQueue(entries) }

    private var entries: [QueueEntry] { loader.value?.map { QueueEntry($0, of: track) } ?? [] }
}
