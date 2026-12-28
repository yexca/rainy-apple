import Foundation
import Observation
import RainyAPI
import RainyKit
import RainyModel
import RainyPlayer

/// The signed-in account as screens see it. It stays the same object when the listener signs in again, so the pages
/// they had open stay open.
@MainActor @Observable
public final class Account {
    /// Changes when content that was loaded before may be out of date.
    public struct Version: Hashable, Sendable {
        var session: Int
        var library: Int
    }

    private struct PlaylistsVersion: Hashable {
        var library: Version
        var changes: Int
    }

    public private(set) var session: AccountSession
    public let stars = Stars()
    public let playlists = Loader<[Playlist]>()
    public let searches: RecentSearches
    public let coverSeeds = CoverSeedsCache()
    /// Goes up when the listener changed a playlist here, which the server does not announce.
    private var playlistChanges = 0
    /// The latest one. A screen shows it for a while and dismisses it.
    public private(set) var notice: Notice?
    public internal(set) var isSigningOut = false
    /// Hears that the listener wants something on this device, and not that the app keeps up with the server.
    @ObservationIgnored var onDownloadRequest: () -> Void = {}

    private var sessionCount = 0
    /// Goes up whenever the listener wants to hear something else.
    @ObservationIgnored private var choices = 0

    init(_ session: AccountSession) {
        self.session = session
        searches = RecentSearches(in: session.directory)
        stars.unsent = { [weak self] in self?.session.outbox.star(type: $0.type, id: $0.id) }
        listen()
    }

    public var player: PlayerStore { session.player }
    public var credential: Credential { session.client.credential }
    public var version: Version { Version(session: sessionCount, library: session.libraryVersion) }
    /// A demo server refuses every change, so there is no use in offering one.
    public var isReadOnly: Bool { credential.token == nil }

    func change(to session: AccountSession) {
        self.session = session
        sessionCount += 1
        listen()
    }

    /// The answers to what the listener starred, also last time.
    private func listen() {
        session.onStarAnswer = { [weak self] answer in
            if let error = answer.refusal {
                self?.say(.failed(error))
            } else {
                self?.stars.note(answer.isOn, for: Stars.Key(type: answer.type, id: answer.id))
            }
        }
    }

    /// Removes the account and everything this device keeps for it.
    func signOut() async throws(CredentialStoreError) {
        try await session.signOut()
        searches.end()
    }

    /// Sends a request for a screen.
    /// - Parameter request: Keeps the answer, to show it when the server is away.
    public func send<Response>(
        _ endpoint: Endpoint<Response>, keptAs request: Endpoint<Response>? = nil
    ) async throws(APIError) -> Response {
        let asked = stars.now
        let answer = try await session.send(endpoint, keptAs: request)
        stars.learn(from: answer, asked: asked)
        return answer
    }

    // MARK: Notices

    func say(_ kind: Notice.Kind) {
        // The listener left the screen, or has to sign in again, which has a screen of its own.
        if case .failed(let error) = kind, error == .canceled || error.isSignedOut { return }
        notice = Notice(kind: kind)
    }

    public func dismiss(_ notice: Notice) {
        if self.notice == notice { self.notice = nil }
    }

    // MARK: Playing

    /// Plays a list. `index` is the song the listener chose.
    public func play(_ tracks: [Track], from index: Int? = nil, shuffled: Bool? = nil) {
        choices += 1
        let chosen = index.map { tracks[$0].id }
        let playable = tracks.filter { !isLost($0) }
        guard !playable.isEmpty else { return say(.nothingToPlay) }
        // The same song can be in a list twice, so the chosen one is found by its place.
        let place = index.map { tracks[..<$0].count { !isLost($0) } }
        if let place, playable.indices.contains(place), playable[place].id == chosen {
            player.play(playable, startingAt: place, shuffled: shuffled)
        } else {
            player.play(playable, shuffled: shuffled)
        }
    }

    /// Plays what is no song of its own, in its order: the songs inside a file, or a station.
    func play(_ entries: [QueueEntry], from index: Int? = nil) {
        choices += 1
        guard !entries.isEmpty else { return say(.nothingToPlay) }
        player.play(entries, startingAt: index, shuffled: false)
    }

    public func play(_ collection: SongCollection, shuffled: Bool) async {
        let isLatest = choose()
        await withTracks(of: collection) { if isLatest() { play($0, shuffled: shuffled) } }
    }

    /// Plays a long list from one of its songs, with what is around it.
    public func play<Query>(_ list: PagedList<Track, Query>, from index: Int) async {
        let isLatest = choose()
        let (tracks, place) = await list.stretch(around: index)
        if isLatest() { play(tracks, from: place) }
    }

    /// How many songs follow the one that the listener wants more of.
    private static let similarCount = 50

    /// Plays a song, and then others like it. When it is the one that plays, or a song inside its file is, that goes
    /// on, and they take the place of what would have come after it.
    public func playSimilar(to track: Track) async {
        let isLatest = choose()
        do {
            let found = try await send(.mix(seeds: [track.id], excluding: [track.id], limit: Self.similarCount))
            guard isLatest() else { return }
            let songs = found.filter { !isLost($0) }
            guard !songs.isEmpty else { return say(.nothingSimilar) }
            guard let index = player.currentIndex, player.current?.track?.id == track.id else {
                return play([track] + songs, from: 0, shuffled: false)
            }
            let others = player.queue[(index + 1)...].map(\.id)
            player.addToQueue(songs)
            // Only now: with nothing left in the queue, infinite mode would look for songs, too.
            player.remove(Set(others))
            player.play()
        } catch {
            say(.failed(error))
        }
    }

    /// Whether there can be songs like this one: the server looks for them, and only for music.
    public func offersSimilar(to track: Track) -> Bool { !track.program && !isLost(track) && !player.isOffline }

    /// Songs that still have to be loaded do not replace what the listener chose after them.
    /// - Returns: Whether this is still the latest choice.
    private func choose() -> () -> Bool {
        choices += 1
        return { [choice = choices] in choice == self.choices }
    }

    public func playNext(_ tracks: [Track]) {
        guard let tracks = playable(tracks) else { return }
        player.playNext(tracks)
        say(.playingNext)
    }

    public func addToQueue(_ tracks: [Track]) {
        guard let tracks = playable(tracks) else { return }
        player.addToQueue(tracks)
        say(.addedToQueue)
    }

    func addToQueue(_ entries: [QueueEntry]) {
        guard !entries.isEmpty else { return say(.nothingToPlay) }
        player.addToQueue(entries)
        say(.addedToQueue)
    }

    public func playNext(_ collection: SongCollection) async { await withTracks(of: collection, playNext) }
    public func addToQueue(_ collection: SongCollection) async { await withTracks(of: collection, addToQueue) }

    private func playable(_ tracks: [Track]) -> [Track]? {
        let tracks = tracks.filter { !isLost($0) }
        if tracks.isEmpty { say(.nothingToPlay) }
        return tracks.isEmpty ? nil : tracks
    }

    private func withTracks(of collection: SongCollection, _ action: ([Track]) -> Void) async {
        do {
            action(try await collection.tracksToPlay(from: self))
        } catch {
            say(.failed(error))
        }
    }

    // MARK: Stars

    /// Shows at once, also without a connection. When the server refuses it later, it is undone and a notice says so.
    public func setStarred<Item: Starrable>(_ item: Item, _ starred: Bool) async where Item.ID == EntityID<Item> {
        await session.outbox.setStar(item.id, starred)
    }

    // MARK: Playlists

    /// Changes when a playlist that was loaded before may be out of date.
    public var playlistsVersion: some Hashable & Sendable {
        PlaylistsVersion(library: version, changes: playlistChanges)
    }

    /// What was loaded of the playlists before is out of date.
    func playlistsChanged() { playlistChanges += 1 }

    public func loadPlaylists() async {
        await playlists.update(to: playlistsVersion, keeping: .playlists, from: self)
    }

    /// The playlists the server has. nil as long as it did not tell: one that is missing in the list from last time may
    /// be there all the same.
    public var knownPlaylists: [Playlist]? { playlists.isFromLastTime ? nil : playlists.value }

    /// - Returns: Whether the server has them now.
    func add(_ songs: SongsToAdd, to playlist: Playlist) async -> Bool {
        do {
            let tracks = try await songs.tracks(from: self)
            guard !tracks.isEmpty else {
                say(.nothingToPlay)
                return false
            }
            _ = try await send(.addTracks(tracks.map(\.id), to: playlist.id))
            playlistsChanged()
            say(.addedToPlaylist(name: playlist.name))
            return true
        } catch {
            say(.notAddedToPlaylist(name: playlist.name, error))
            return false
        }
    }

    /// Creates a playlist, also an empty one.
    /// - Returns: Whether it is there now.
    func createPlaylist(named name: String, with songs: SongsToAdd? = nil) async -> Bool {
        do {
            let tracks = try await songs?.tracks(from: self) ?? []
            let playlist = try await send(.createPlaylist(name: name, tracks: tracks.map(\.id)))
            playlistsChanged()
            if songs != nil { say(.addedToPlaylist(name: playlist.name)) }
            return true
        } catch {
            say(.playlistNotCreated(name: name, error))
            return false
        }
    }

    /// Deletes a playlist for everybody. Its songs stay, also in the queue.
    public func delete(_ playlist: Playlist) async {
        do {
            try await send(.deletePlaylist(playlist.id))
        } catch .server(_, .notFound, _) {
            // Somebody else deleted it, or the answer to an earlier try was lost.
        } catch {
            return say(.failed(error))
        }
        // Its pages close with this and do not ask for it once more.
        if let all = playlists.value {
            playlists.replace(with: all.filter { $0.id != playlist.id }, isFromLastTime: playlists.isFromLastTime)
        }
        playlistsChanged()
        say(.playlistDeleted(name: playlist.name))
    }
}
