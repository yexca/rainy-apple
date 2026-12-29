import Foundation
import LoopbackServer
import RainyAPI
import RainyModel
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyScreens

@Suite(.ownDirectory)
@MainActor
struct AccountTests {
    private let rainy: FakeRainy
    private let account: Account

    init() async throws {
        rainy = try await FakeRainy()
        account = try await .signedIn(to: rainy)
    }

    /// An empty text is an answer without content.
    private func answer(_ answers: [String: String]) {
        rainy.change {
            $0.intercept = { request, reply in
                guard let json = answers["\(request.method) \(request.path)"] else { return false }
                if json.isEmpty { try await reply.send(204) } else { try await reply.send(json: json) }
                return true
            }
        }
    }

    private var queued: [String] { account.player.queue.compactMap(\.track?.id.rawValue) }

    // MARK: Playing

    @Test func aListPlaysFromTheSongThatWasChosen() {
        var tracks = FakeRainy.tracks + FakeRainy.tracks
        tracks[0].missing = true
        // The second time the same song is in the list.
        account.play(tracks, from: 5)
        #expect(queued == ["t2", "t3", "t4", "t1", "t2", "t3", "t4"])
        #expect(account.player.currentIndex == 4)
    }

    @Test func songsWithoutAFileDoNotPlay() {
        var track = FakeRainy.tracks[0]
        track.missing = true
        account.play([track], from: 0)
        #expect(queued.isEmpty)
        #expect(account.notice?.kind == .nothingToPlay)
        account.playNext([track])
        #expect(queued.isEmpty)
    }

    @Test func theLatestChoicePlaysWhateverIsAnsweredFirst() async throws {
        let (gate, open) = AsyncStream<Never>.makeStream()
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == "/api/playlists/slow" else { return false }
                for await _ in gate {}
                try await reply.send(json: #"{"id": "slow", "name": "Slow", "tracks": [{"id": "t4"}]}"#)
                return true
            }
        }
        let slow = Task { await account.play(.playlist("slow"), shuffled: false) }
        try await until { rainy.count("GET /api/playlists/slow") == 1 }
        account.play(FakeRainy.tracks, from: 1)
        open.finish()
        await slow.value
        #expect(account.player.current?.track?.id == "t2")
        #expect(account.notice == nil)

        await account.play(.playlist("slow"), shuffled: false)
        #expect(account.player.current?.track?.id == "t4")
    }

    @Test func aLongListPlaysFromTheSongThatWasChosen() async {
        let list = PagedList<Track, String>(pageSize: 2)
        await list.update(to: 1, query: "") { _, offset, limit in
            Page(items: Array(FakeRainy.tracks.dropFirst(offset).prefix(limit)), total: FakeRainy.tracks.count)
        }
        #expect(list.items.count == 2)
        await account.play(list, from: 1)
        #expect(queued == ["t1", "t2", "t3", "t4"])
        #expect(account.player.currentIndex == 1)
    }

    /// The page may show more filters by now than the list that is still on the screen.
    @Test func aFilteredListPlaysAsItIsFiltered() async {
        let rare = ListFilter(text: "rare", isStarred: true)
        let list = PagedList<Track, TrackQuery>(pageSize: 1)
        await list.update(to: 1, query: SongSort.title.query(.ascending, filter: rare)) { query, offset, limit in
            let found = query.filter == rare ? Array(FakeRainy.tracks[1...2]) : FakeRainy.tracks
            return Page(items: Array(found.dropFirst(offset).prefix(limit)), total: found.count)
        }
        await account.play(list, from: 0)
        #expect(queued == ["t2", "t3"])
    }

    @Test func aCollectionThatCannotBeLoadedSaysSo() async {
        await account.play(.playlist("gone"), shuffled: false)
        guard case .failed(.server(status: 404, _, _)) = account.notice?.kind else {
            return #expect(Bool(false), "\(String(describing: account.notice))")
        }
    }

    // MARK: Stars

    @Test func aStarReachesTheServerAndTheQueue() async throws {
        account.play(FakeRainy.tracks)
        await account.setStarred(FakeRainy.tracks[0], true)
        #expect(account.stars.isStarred(FakeRainy.tracks[0]))
        try await until { account.stars.version == 1 }
        #expect(rainy.now.stars == ["track/t1"])
        #expect(account.stars.isStarred(FakeRainy.tracks[0]))
        try await until { account.player.queue.first { $0.track?.id == "t1" }?.track?.isStarred == true }
        #expect(account.notice == nil)
    }

    @Test func aStarTheServerRefusesIsUndone() async throws {
        rainy.server.isOffline = true
        rainy.change { $0.gone = ["t1"] }
        await account.setStarred(FakeRainy.tracks[0], true)
        await account.session.outbox.flush()
        #expect(account.stars.isStarred(FakeRainy.tracks[0]))
        #expect(account.notice == nil, "Nobody has to hear that there is no connection")

        rainy.server.isOffline = false
        account.session.enterForeground()
        try await until { account.notice != nil }
        guard case .failed(.server(status: 404, _, _)) = account.notice?.kind else {
            return #expect(Bool(false), "\(String(describing: account.notice))")
        }
        #expect(!account.stars.isStarred(FakeRainy.tracks[0]))
        #expect(account.stars.version == 0)
    }

    @Test func aStarFromLastTimeShowsUntilTheServerHasIt() async throws {
        rainy.server.isOffline = true
        await account.setStarred(FakeRainy.tracks[0], true)
        await account.session.close()

        let next = try await Account.signedIn(to: rainy, in: account.session.directory)
        await next.session.outbox.load()
        #expect(next.stars.isStarred(FakeRainy.tracks[0]))
        #expect(next.session.unsentCount == 1)
        rainy.server.isOffline = false
        next.session.enterForeground()
        try await until { next.session.unsentCount == 0 }
        #expect(rainy.now.stars == ["track/t1"])
        #expect(next.stars.isStarred(FakeRainy.tracks[0]))
        await next.session.close()
    }

    @Test func aStarChangesOnlyListsOfFavorites() async throws {
        let all = SongSort.title.query(.ascending)
        let favorites = SongSort.title.query(.ascending, filter: ListFilter(isStarred: true))
        let versions = (account.version(for: all), account.version(for: favorites))
        await account.setStarred(FakeRainy.tracks[0], true)
        try await until { account.version(for: favorites) != versions.1 }
        #expect(account.version(for: all) == versions.0)
    }

    /// Signing in again makes a new session, and what it hears belongs to the same account.
    @Test func theNextSessionOfAnAccountTellsItsStarsToo() async throws {
        rainy.server.isOffline = true
        await account.setStarred(FakeRainy.tracks[0], true)
        await account.session.close()
        let next = try await Account.signedIn(to: rainy, in: account.session.directory).session
        account.change(to: next)
        // Not before, or the account that `signedIn` made could be told. And a try that began without the server would
        // be the one the last line waits for.
        await next.outbox.flush()
        rainy.server.isOffline = false
        await next.outbox.flush()
        #expect(account.stars.isStarred(FakeRainy.tracks[0]))
        #expect(rainy.now.stars == ["track/t1"])
        await account.setStarred(FakeRainy.tracks[1], true)
        try await until { rainy.now.stars.count == 2 }
        await next.close()
    }

    // MARK: Playlists

    @Test func aChangedPlaylistIsLoadedAgain() async {
        answer([
            "GET /api/playlists": #"[{"id": "p1", "name": "Rain"}]"#,
            "POST /api/playlists": #"{"id": "p2", "name": "New"}"#,
        ])
        await account.loadPlaylists()
        await account.loadPlaylists()
        #expect(rainy.count("GET /api/playlists") == 1)
        #expect(await account.createPlaylist(named: "New", with: SongsToAdd(FakeRainy.tracks)))
        #expect(account.notice?.kind == .addedToPlaylist(name: "New"))
        await account.loadPlaylists()
        #expect(rainy.count("GET /api/playlists") == 2)
    }

    @Test func aDeletedPlaylistIsGoneAtOnceAndPlaysOn() async throws {
        rainy.change {
            $0.playlists = [
                FakeRainy.SharedList(id: "p1", name: "Rain", trackIds: ["t1", "t2"]),
                FakeRainy.SharedList(id: "p2", name: "Sun"),
            ]
        }
        await account.loadPlaylists()
        await account.play(.playlist("p1"), shuffled: false)
        let version = AnyHashable(account.playlistsVersion)
        await account.delete(try #require(account.playlists.value?.first))
        #expect(rainy.now.playlists.map(\.id) == ["p2"])
        #expect(account.playlists.value?.map(\.id) == ["p2"])
        #expect(AnyHashable(account.playlistsVersion) != version)
        #expect(account.notice?.kind == .playlistDeleted(name: "Rain"))
        #expect(queued == ["t1", "t2"])
    }

    @Test func aPlaylistThatIsGoneAlreadyIsDeleted() async throws {
        rainy.change { $0.playlists = [FakeRainy.SharedList(id: "p1", name: "Rain")] }
        await account.loadPlaylists()
        rainy.change { $0.playlists = [] }
        await account.delete(try #require(account.playlists.value?.first))
        #expect(account.playlists.value?.isEmpty == true)
    }

    @Test func aPlaylistTheServerKeepsStays() async throws {
        rainy.change { $0.playlists = [FakeRainy.SharedList(id: "p1", name: "Rain", readonly: true)] }
        await account.loadPlaylists()
        await account.delete(try #require(account.playlists.value?.first))
        #expect(account.playlists.value?.count == 1)
        guard case .failed(.server(status: 403, _, _)) = account.notice?.kind else {
            return #expect(Bool(false), "\(String(describing: account.notice))")
        }
    }

    // MARK: Lyrics

    @Test func aSongWithoutLyricsHasAnEmptySheet() async throws {
        let sheet = try await account.lyrics(of: QueueEntry(FakeRainy.tracks[0]))
        #expect(sheet.isEmpty)
    }
}
