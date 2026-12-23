import Foundation
import Observation
import RainyAPI
import RainyKit
import RainyModel
import RainyPlayer

/// The page of an album. For a show, it also knows how far the listener is.
@MainActor @Observable
public final class AlbumModel {
    public struct Content: Sendable {
        public let detail: AlbumDetail
        /// nil for an album of songs.
        public let show: Show?
        /// The plays the server had taken when it answered.
        fileprivate let plays: Int
    }

    /// Changes when the positions that were loaded before may be out of date.
    public struct ProgressVersion: Hashable, Sendable {
        var account: Account.Version
        var progress: ListeningProgress
        var episodes: [Track.ID]
    }

    private struct PositionsVersion: Hashable {
        var account: Account.Version
        var positions: Int
        var episodes: [Track.ID]
    }

    public let id: Album.ID
    public let loader = Loader<Content>()
    /// Where the listener stopped, in seconds.
    private let positions = Loader<[Track.ID: TimeInterval]>()

    public init(_ id: Album.ID) { self.id = id }

    public func load(from account: Account) async {
        await loader.update(to: account.version) { [id] () async throws(APIError) in
            let plays = account.session.progress.plays
            let detail = try await account.send(.album(id))
            return Content(detail: detail, show: detail.album.program ? Show(detail.tracks) : nil, plays: plays)
        }
    }

    public func reload(from account: Account) async {
        await loader.reload()
        guard let show else { return }
        await positions.reload { () async throws(APIError) in try await account.positions(in: show.episodes.map(\.id)) }
    }

    // MARK: A show

    private var show: Show? { loader.value?.show }

    public func progressVersion(for account: Account) -> ProgressVersion {
        ProgressVersion(
            account: account.version, progress: account.session.progress, episodes: show?.episodes.map(\.id) ?? []
        )
    }

    /// Asks how far the listener is, after everything that changes it.
    public func loadProgress(from account: Account) async {
        let progress = account.session.progress
        // An episode without a position is played once it has a play, which the album tells.
        if let content = loader.value, content.plays != progress.plays { await loader.reload() }
        guard let episodes = show?.episodes.map(\.id) else { return }
        let version = PositionsVersion(account: account.version, positions: progress.positions, episodes: episodes)
        await positions.update(to: version) { () async throws(APIError) in try await account.positions(in: episodes) }
    }

    /// nil until the server told.
    public func progress(of episode: Track) -> EpisodeProgress? {
        positions.value.map { EpisodeProgress(of: episode, bookmark: $0[episode.id]) }
    }

    /// Where the show goes on is not known before the first answer. Without one, the player still finds the place
    /// within an episode.
    public var canContinue: Bool {
        show?.episodes.isEmpty == false && (positions.value != nil || positions.error != nil)
    }

    /// Whether the listener has heard anything of the show.
    public var isStarted: Bool { show?.episodes.contains { (progress(of: $0) ?? .new) != .new } == true }

    /// Plays the show in its order, from the first episode that is not finished.
    public func continueShow(with account: Account) {
        let episodes = show?.episodes.filter { !$0.missing } ?? []
        let next = EpisodeProgress.indexToContinue(episodes, bookmarks: positions.value ?? [:])
        account.play(episodes, from: next, shuffled: false)
    }
}

private extension Account {
    /// The ids are part of the URL, whose length proxies limit.
    func positions(in episodes: [Track.ID]) async throws(APIError) -> [Track.ID: TimeInterval] {
        var positions: [Track.ID: TimeInterval] = [:]
        for start in stride(from: 0, to: episodes.count, by: 100) {
            let batch = Array(episodes[start..<min(start + 100, episodes.count)])
            for bookmark in try await send(.bookmarks(of: batch)) {
                positions[bookmark.trackId] = TimeInterval(bookmark.positionMs) / 1000
            }
        }
        return positions
    }
}
