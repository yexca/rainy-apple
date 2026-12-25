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
        fileprivate let asked: Int

        /// - Parameter asked: What the outbox counted before the request. 0 for an answer from last time, which may
        ///   lack everything that was done here.
        fileprivate init(_ detail: AlbumDetail, plays: Int, asked: Int) {
            self.detail = detail
            show = detail.album.program ? Show(detail.tracks) : nil
            (self.plays, self.asked) = (plays, asked)
        }
    }

    fileprivate struct Positions: Sendable {
        /// Where the listener stopped, in seconds.
        let bookmarks: [Track.ID: TimeInterval]
        let asked: Int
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
    private let positions = Loader<Positions>()

    public init(_ id: Album.ID) { self.id = id }

    public func load(from account: Account) async {
        let request = Endpoint.album(id)
        await loader.update(to: account.version, last: {
            await account.session.lastAnswer(to: request).map {
                Content($0, plays: account.session.progress.plays, asked: 0)
            }
        }, { () async throws(APIError) in
            let (plays, asked) = (account.session.progress.plays, account.session.outbox.answers)
            return Content(try await account.send(request, keptAs: request), plays: plays, asked: asked)
        })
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

    /// nil until the server told, unless the listener heard something of it here since.
    public func progress(of episode: Track, for account: Account) -> EpisodeProgress? {
        let latest = latest(of: episode, for: account)
        guard positions.value != nil || latest.isFromHere else { return nil }
        return EpisodeProgress(of: latest.episode, bookmark: latest.bookmark)
    }

    /// What the server told, with what happened here since on top. It may not even know of that yet.
    private func latest(
        of episode: Track, for account: Account
    ) -> (episode: Track, bookmark: TimeInterval?, isFromHere: Bool) {
        let outbox = account.session.outbox
        var episode = episode
        if outbox.hasPlay(of: episode.id, since: loader.value?.asked ?? 0) { episode.playCount += 1 }
        if let position = outbox.position(in: episode.id, since: positions.value?.asked ?? 0) {
            return (episode, position, true)
        }
        return (episode, positions.value?.bookmarks[episode.id], false)
    }

    /// Where the show goes on is not known before the first answer. Without one, the player still finds the place
    /// within an episode.
    public var canContinue: Bool {
        show?.episodes.isEmpty == false && (positions.value != nil || positions.error != nil)
    }

    /// Whether the listener has heard anything of the show.
    public func isStarted(for account: Account) -> Bool {
        show?.episodes.contains { (progress(of: $0, for: account) ?? .new) != .new } == true
    }

    /// Plays the show in its order, from the first episode that is not finished.
    public func continueShow(with account: Account) {
        let episodes = show?.episodes.filter { !account.isLost($0) } ?? []
        let latest = episodes.map { self.latest(of: $0, for: account) }
        let bookmarks = Dictionary(latest.map { ($0.episode.id, $0.bookmark) }) { first, _ in first }
        let next = EpisodeProgress.indexToContinue(latest.map(\.episode), bookmarks: bookmarks.compactMapValues { $0 })
        account.play(episodes, from: next, shuffled: false)
    }
}

private extension Account {
    /// The ids are part of the URL, whose length proxies limit.
    func positions(in episodes: [Track.ID]) async throws(APIError) -> AlbumModel.Positions {
        let asked = session.outbox.answers
        var positions: [Track.ID: TimeInterval] = [:]
        for start in stride(from: 0, to: episodes.count, by: 100) {
            let batch = Array(episodes[start..<min(start + 100, episodes.count)])
            for bookmark in try await send(.bookmarks(of: batch)) {
                positions[bookmark.trackId] = TimeInterval(bookmark.positionMs) / 1000
            }
        }
        return AlbumModel.Positions(bookmarks: positions, asked: asked)
    }
}
