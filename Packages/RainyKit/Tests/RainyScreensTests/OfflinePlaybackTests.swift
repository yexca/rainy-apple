import Foundation
import RainyAPI
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyScreens

/// What the listener can play while the server is away.
@Suite(.ownDirectory)
@MainActor
struct OfflinePlaybackTests {
    private let rainy: FakeRainy
    private let directory = TestDirectory.url.appending(path: "account")
    private let songs = FakeRainy.album("a1", ["s1", "s2"]).tracks
    private let station = RadioStation(id: "r1", name: "Rain", streamUrl: "http://127.0.0.1:9/rain")

    init() async throws {
        rainy = try await FakeRainy()
        rainy.change {
            $0.albums = [FakeRainy.album("a1", ["s1", "s2"]), FakeRainy.album("a2", ["n1", "n2"])]
            $0.playlists = [.init(id: "p1", name: "Showers", trackIds: ["n2", "s1"])]
        }
    }

    /// An account that has downloaded these, and then lost the server.
    private func offline(
        with items: [DownloadItem], at time: ManualTime? = nil,
        before: (Account) async throws -> Void = { _ in }
    ) async throws -> Account {
        let account = try await Account.signedIn(to: rainy, in: directory, time: time)
        try await until { account.session.downloads.canDownload }
        for item in items { account.perform(.download, on: item) }
        try await until("the downloads") {
            account.session.downloads.collections.allSatisfy { $0.state == .finished }
        }
        try await before(account)
        rainy.server.isOffline = true
        try await until {
            // The answer to an earlier question may still be on its way, and nobody asks twice at a time.
            if !account.player.isOffline { account.player.checkConnection() }
            return account.player.isOffline
        }
        return account
    }

    private func ids(_ account: Account) -> [Track.ID] { account.player.queue.compactMap(\.track?.id) }

    // MARK: What can play

    @Test func onlyWhatIsHereCanPlay() async throws {
        let account = try await offline(with: [.song(songs[0])]) { account in
            #expect(account.canPlay(songs[1]), "The server is there")
        }
        #expect(account.canPlay(songs[0]))
        #expect(!account.canPlay(songs[1]))
        #expect(account.canPlay(songs))
        #expect(!account.canPlay([songs[1]]))
        #expect(!account.canPlay([]))
        #expect(!account.isLost(songs[1]), "It only has to wait")
    }

    /// The server has the song but lost its file.
    @Test func aMissingSongPlaysWhereItIsDownloaded() async throws {
        let account = try await Account.signedIn(to: rainy, in: directory)
        try await until { account.session.downloads.canDownload }
        account.perform(.download, on: songs[0])
        try await until { account.isHere(songs[0]) }
        let missing = songs.map { song in
            var song = song
            song.missing = true
            return song
        }
        #expect(account.canPlay(missing[0]))
        #expect(!account.isLost(missing[0]))
        #expect(!account.canPlay(missing[1]))
        #expect(account.isLost(missing[1]))
        account.play(missing.reversed(), from: 1)
        #expect(ids(account) == ["s1"])
        #expect(account.player.currentIndex == 0)
        account.addToQueue(missing)
        #expect(ids(account) == ["s1", "s1"])
        #expect(account.songToPlay(missing[0]) != nil)
        #expect(account.songToPlay(missing[1]) == nil)
    }

    @Test func aSongInsideAFileNeedsThatFile() async throws {
        let account = try await offline(with: [.song(songs[0])])
        let segment = TrackSegment(position: 1, startMs: 0, endMs: 1000, title: "First")
        #expect(account.canPlay(QueueEntry(segment, of: songs[0])))
        #expect(!account.canPlay(QueueEntry(segment, of: songs[1])))
    }

    /// It does not come from the server.
    @Test func aStationOnlyNeedsANetwork() async throws {
        let account = try await offline(with: [])
        #expect(account.canPlay(QueueEntry(station)))
        account.player.networkChanged(isAvailable: false)
        #expect(!account.canPlay(QueueEntry(station)))
    }

    @Test func theMenuStillQueuesWhatHasToWait() async throws {
        let account = try await offline(with: [])
        account.playNext([songs[1]])
        account.addToQueue([songs[0]])
        #expect(ids(account) == ["s2", "s1"])
        #expect(account.notice?.kind == .addedToQueue)
    }

    // MARK: Playing from a menu

    @Test func whatIsDownloadedComesBeforeTheLastAnswer() async throws {
        let time = ManualTime()
        let account = try await offline(with: [.playlist(Playlist(id: "p1"))], at: time) { account in
            // The page was open before the list had only one song left.
            await PlaylistModel("p1").load(from: account)
            rainy.change {
                $0.playlists[0].trackIds = ["s1"]
                $0.playlists[0].updatedAt += 60
            }
            time.pass(900)
            account.session.downloads.libraryChanged()
            try await until { account.session.downloads.tracks(of: .playlist("p1")).count == 1 }
        }
        await account.play(.playlist("p1"), shuffled: false)
        #expect(ids(account) == ["s1"])
        #expect(account.notice == nil)
    }

    @Test func theLastAnswerIsNextAndThenThereIsAnError() async throws {
        let account = try await offline(with: []) { account in
            await AlbumModel("a2").load(from: account)
            await PlaylistModel("p1").load(from: account)
        }
        await account.addToQueue(.album("a2"))
        #expect(ids(account) == ["n1", "n2"])
        await account.addToQueue(.playlist("p1"))
        #expect(ids(account) == ["n1", "n2", "n2", "s1"])
        #expect(account.notice?.kind == .addedToQueue)
        await account.addToQueue(.album("a1"))
        #expect(ids(account).count == 4)
        guard case .failed(let error) = account.notice?.kind else { Issue.record("There is no error"); return }
        #expect(!error.isRefusal)
    }

    /// Nobody noticed yet that the server is away.
    @Test func theFirstRequestWithoutAnAnswerCountsAsWell() async throws {
        let account = try await Account.signedIn(to: rainy, in: directory)
        await AlbumModel("a2").load(from: account)
        try await until { rainy.count("GET /api/me") > 0 }
        rainy.server.isOffline = true
        await account.play(.album("a2"), shuffled: false)
        #expect(ids(account) == ["n1", "n2"])
    }

    /// The server is there and says no, so what this device knows is wrong.
    @Test(arguments: [403, 404])
    func aRefusalIsAnError(status: Int) async throws {
        let account = try await Account.signedIn(to: rainy, in: directory)
        try await until { account.session.downloads.canDownload }
        account.perform(.download, on: .album(Album(id: "a1")))
        try await until { account.session.downloads.collections.first?.state == .finished }
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == "/api/albums/a1" else { return false }
                let code = status == 404 ? "not_found" : "forbidden"
                try await reply.send(status, json: #"{"error":{"code":"\#(code)","message":""}}"#)
                return true
            }
        }
        await account.play(.album("a1"), shuffled: false)
        #expect(account.player.queue.isEmpty)
        guard case .failed(let error) = account.notice?.kind else { Issue.record("There is no error"); return }
        #expect(error.isRefusal)
    }

    @Test func aShowPlaysInTheOrderOfItsPage() async throws {
        let days = ["e1": "2026-03-01", "e2": "2026-01-01", "e3": "2026-02-01"]
        rainy.change {
            var show = FakeRainy.album("show", ["e1", "e2", "e3"]) { track in
                (track.program, track.date) = (true, days[track.id.rawValue] ?? "")
            }
            show.album.program = true
            $0.albums.append(show)
        }
        let account = try await offline(with: [.album(Album(id: "show"))])
        await account.play(.album("show"), shuffled: false)
        #expect(ids(account) == ["e2", "e3", "e1"])
        #expect(account.downloadedTracks(of: .album("show")).map(\.id) == ["e2", "e3", "e1"])
    }

    /// The server is not there to pick songs, or to list those of an artist.
    @Test func theRestOfTheLibraryIsWhatIsDownloaded() async throws {
        rainy.change {
            $0.albums[0] = FakeRainy.album("a1", ["s1", "s2"]) { track in
                track.artists = [ArtistRef(id: track.id == "s1" ? "ar1" : "ar2", name: "")]
            }
        }
        let account = try await offline(with: [.album(Album(id: "a1"))])
        await account.play(.library, shuffled: false)
        #expect(ids(account) == ["s1", "s2"])
        await account.play(.artist("ar2"), shuffled: false)
        #expect(ids(account) == ["s2"])
        await account.play(.artist("ar3"), shuffled: false)
        #expect(ids(account) == ["s2"])
        #expect(account.notice != nil)
    }

    /// A playlist is not filled with songs that may have changed since.
    @Test func whatIsAddedToAPlaylistComesFromTheServer() async throws {
        let account = try await offline(with: [.album(Album(id: "a1"))])
        await #expect(throws: APIError.self) { try await SongsToAdd(.album("a1")).tracks(from: account) }
    }
}
