import Foundation
import RainyAPI
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyScreens
@testable import RainyStore

/// What the pages show in a run of the app that begins without the server.
@Suite(.ownDirectory)
@MainActor
struct LastContentTests {
    private let rainy: FakeRainy
    private let directory = TestDirectory.url.appending(path: "account")
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    /// Eight o'clock on a Friday evening in Tokyo.
    private let friday = Date(timeIntervalSince1970: 1_790_938_800)
    private let albums = AlbumSort.name.query(.ascending, seed: 1)
    private let songs = SongSort.title.query(.ascending)
    private let artists = ArtistSort.name.query(.ascending)

    init() async throws {
        rainy = try await FakeRainy()
        rainy.change {
            var artist = Artist(id: "ar1")
            (artist.name, artist.indexKey, artist.albumCount) = ("Rain", "R", 1)
            $0.artists = [artist]
            $0.albums = [Self.album("al1", ["s1", "s2"]), Self.album("show", ["e1", "e2"], isShow: true)]
            $0.playlists = [FakeRainy.SharedList(id: "p1", name: "Showers", trackIds: ["s1"])]
            $0.stars = ["track/s1"]
            $0.music.segments = ["s1": [TrackSegment(position: 1, startMs: 0, endMs: 1000, title: "First")]]
            $0.answers = [
                "/api/home": #"{"recentlyAdded": [{"id": "al1"}]}"#,
                "/api/recommend/daily": #"{"date": "2026-10-02", "tracks": [{"id": "s1"}]}"#,
                "/api/recommend/weekly": #"{"week": "2026-09-28", "tracks": [{"id": "s2"}]}"#,
                "/api/recommend/picks": #"{"quick": [{"id": "s1"}]}"#,
                "/api/listening/report": #"{"totals": {"plays": 12, "duration": 3600}}"#,
                "/api/albums": #"{"items": [{"id": "al1"}], "total": 1}"#,
                "/api/tracks": #"{"items": [{"id": "s1"}], "total": 1}"#,
                "/api/artists/ar1": #"{"id": "ar1", "name": "Rain", "albums": [{"id": "al1"}]}"#,
                "/api/programs": #"[{"id": "show", "episodes": 2}]"#,
                "/api/radios": #"[{"id": "r1", "name": "Drizzle"}]"#,
                "/api/lyrics/s1": #"{"synced": true, "lines": [{"start": 900, "text": "Rain"}]}"#,
                "/api/genres": #"[{"name": "Rock", "songCount": 1, "albumCount": 1}]"#,
                "/api/search": #"{"artists": [], "albums": [{"id": "al1"}], "tracks": []}"#,
            ]
        }
    }

    private nonisolated static func album(
        _ id: Album.ID, _ ids: [Track.ID], isShow: Bool = false
    ) -> FakeRainy.SharedAlbum {
        var album = Album(id: id)
        (album.name, album.program) = ("Album \(id)", isShow)
        return FakeRainy.SharedAlbum(album: album, tracks: ids.map { id in
            var track = FakeRainy.tracks[0]
            (track.id, track.albumId, track.program) = (id, album.id, isShow)
            (track.duration, track.size) = (isShow ? 600 : 2, FakeRainy.fileSize)
            return track
        })
    }

    private func signIn() async throws -> Account { try await .signedIn(to: rainy, in: directory) }

    /// The app ends, and starts again without the server.
    private func restartAlone(after account: Account) async throws -> Account {
        await account.session.close()
        rainy.server.isOffline = true
        return try await signIn()
    }

    private func kept() async throws -> Set<String> {
        let store = await TestDirectory.openStore(directory)
        let requests = try await store.database.read { try String.fetchAll($0, sql: "SELECT request FROM snapshot") }
        await store.close()
        return Set(requests)
    }

    /// Every page once, each as if it was just opened.
    @MainActor
    private struct Pages {
        let home = HomeModel()
        let albums = PagedList<Album, AlbumQuery>()
        let songs = PagedList<Track, TrackQuery>()
        let artists = ArtistsModel()
        let favorites = Loader<SearchResult>()
        let album = AlbumModel("al1")
        let artist = Loader<ArtistDetail>()
        let playlist = PlaylistModel("p1")
        let lyrics = Loader<LyricSheet>()
        let segments = SegmentsModel(FakeRainy.tracks[0].with(id: "s1"))
        let shows = Loader<[ProgramShow]>()
        let stations = Loader<[RadioStation]>()
    }

    private func open(_ pages: Pages, for account: Account) async {
        await pages.home.loadShelves(from: account)
        _ = await pages.home.loadMixes(at: friday, in: tokyo, from: account)
        await pages.albums.load(albums, from: account)
        await pages.songs.load(songs, from: account)
        await pages.artists.load(artists, from: account)
        await pages.favorites.loadFavorites(from: account)
        await account.loadPlaylists()
        await pages.album.load(from: account)
        await pages.artist.load("ar1", from: account)
        await pages.playlist.load(from: account)
        await pages.lyrics.load(QueueEntry(pages.segments.track), from: account)
        await pages.segments.load(from: account)
        await pages.shows.loadShows(from: account)
        await pages.stations.loadStations(from: account)
    }

    // MARK: Every page

    @Test func everyPageThatWasOpenIsThereAgain() async throws {
        let first = try await signIn()
        let before = Pages()
        await open(before, for: first)
        let second = try await restartAlone(after: first)
        let pages = Pages()
        await open(pages, for: second)

        #expect(pages.home.shelves.value?.recentlyAdded.map(\.id) == ["al1"])
        #expect(pages.home.suggestion(.daily)?.tracks.map(\.id) == ["s1"])
        #expect(pages.home.suggestion(.weekly)?.tracks.map(\.id) == ["s2"])
        #expect(pages.albums.items.map(\.id) == ["al1"])
        #expect(pages.songs.items.map(\.id) == ["s1"])
        #expect(pages.artists.content == before.artists.content)
        #expect(pages.artists.content != nil)
        #expect(pages.favorites.value?.tracks.map(\.id) == ["s1"])
        #expect(second.playlists.value?.map(\.id) == ["p1"])
        #expect(pages.album.loader.value?.detail.tracks.map(\.id) == ["s1", "s2"])
        #expect(pages.artist.value?.artist.name == "Rain")
        #expect(pages.playlist.rows.map(\.track.id) == ["s1"])
        #expect(pages.lyrics.value?.isEmpty == false)
        #expect(pages.segments.loader.value?.map(\.title) == ["First"])
        #expect(pages.shows.value?.map(\.album.id) == ["show"])
        #expect(pages.stations.value?.map(\.id) == ["r1"])
        let notes = [
            pages.home.shelves.note, pages.home.mix(.daily).note, pages.home.mix(.weekly).note, pages.albums.note,
            pages.songs.note, pages.artists.note, pages.favorites.note, second.playlists.note,
            pages.album.loader.note, pages.artist.note, pages.playlist.loader.note, pages.lyrics.note,
            pages.segments.loader.note, pages.shows.note, pages.stations.note,
        ]
        #expect(notes.allSatisfy { $0 == .fromLastTime })

        // The server is back, and has other content.
        rainy.change { $0.answers["/api/home"] = #"{"recentlyAdded": [{"id": "al2"}]}"# }
        rainy.server.isOffline = false
        await open(pages, for: second)
        #expect(pages.home.shelves.value?.recentlyAdded.map(\.id) == ["al2"])
        #expect(pages.home.shelves.note == nil)
        #expect(pages.artists.note == nil)
        #expect(!pages.album.loader.isFromLastTime)
    }

    @Test func onlyThesePagesAreKept() async throws {
        let account = try await signIn()
        let pages = Pages()
        await open(pages, for: account)
        // And everything else a listener can look at.
        await pages.home.reshuffle(from: account)
        await pages.home.loadPicks(for: 1, at: friday, from: account)
        _ = await pages.home.loadRecap(at: friday, in: tokyo, from: account)
        let filter = ListFilterModel()
        await filter.loadGenres(from: account)
        let typed = ListFilter(text: "rain")
        await PagedList<Album, AlbumQuery>().load(
            AlbumSort.name.query(.ascending, seed: 1, filter: typed), from: account
        )
        await PagedList<Track, TrackQuery>().load(SongSort.title.query(.ascending, filter: typed), from: account)
        await pages.artists.load(ArtistSort.name.query(.ascending, filter: typed), from: account)
        _ = try await account.send(.search("rain"))
        _ = try await account.send(.listeningReport())
        _ = await pages.songs.stretch(around: 0)
        await account.play(.album("show"), shuffled: false)
        await account.session.close()

        let expected = [
            Endpoint.home().key, Endpoint.dailyMix(timeZone: tokyo).key, Endpoint.weeklyMix(timeZone: tokyo).key,
            Endpoint.albums(AlbumSort.name.query(.ascending, seed: 1), offset: 0, limit: 100).key,
            Endpoint.tracks(songs, offset: 0, limit: 100).key, Endpoint.artists(artists, offset: 0, limit: 1000).key,
            Endpoint.starred.key, Endpoint.playlists.key, Endpoint.album("al1").key, Endpoint.artist("ar1").key,
            Endpoint.playlist("p1").key, Endpoint.lyrics(of: "s1").key, Endpoint.segments(of: "s1").key,
            Endpoint.programs.key, Endpoint.radios.key,
        ]
        #expect(try await kept().subtracting([Endpoint.status.key]) == Set(expected))
    }

    @Test func anotherAccountSeesNothingOfIt() async throws {
        let first = try await signIn()
        await open(Pages(), for: first)
        await first.session.close()
        rainy.server.isOffline = true
        let other = try await Account.signedIn(to: rainy)
        let pages = Pages()
        await open(pages, for: other)
        #expect(pages.home.shelves.value == nil)
        #expect(pages.albums.items.isEmpty)
        #expect(pages.artists.content == nil)
        #expect(pages.album.loader.value == nil)
        #expect(other.playlists.value == nil)
        #expect(pages.home.shelves.error != nil)
        #expect(pages.home.shelves.note == .failed(try #require(pages.home.shelves.error)))
    }

    @Test func whatTheServerDoesNotHaveAnyMoreIsGone() async throws {
        let first = try await signIn()
        await AlbumModel("al1").load(from: first)
        await first.session.close()
        rainy.change { $0.albums = [] }
        let second = try await signIn()
        let page = AlbumModel("al1")
        await page.load(from: second)
        #expect(page.loader.value == nil)
        #expect(page.loader.error?.isRefusal == true)

        let third = try await restartAlone(after: second)
        let again = AlbumModel("al1")
        await again.load(from: third)
        #expect(again.loader.value == nil)
        #expect(again.loader.error?.isRefusal == false)
    }

    // MARK: Old content is no news

    @Test func aStarFromNowIsNotUndoneByOldContent() async throws {
        let first = try await signIn()
        await AlbumModel("al1").load(from: first)
        await first.session.close()

        let account = try await signIn()
        let song = Self.album("al1", ["s2"]).tracks[0]
        await account.setStarred(song, true)
        try await until { account.stars.version == 1 }
        rainy.server.isOffline = true
        let page = AlbumModel("al1")
        await page.load(from: account)
        let old = try #require(page.loader.value?.detail.tracks.last)
        #expect(old.id == song.id)
        #expect(!old.isStarred)
        #expect(account.stars.isStarred(old), "The server took it after that")
    }

    @Test func whatIsNotSentYetIsOnTopOfOldContent() async throws {
        let first = try await signIn()
        await AlbumModel("show").load(from: first)
        await Loader<SearchResult>().loadFavorites(from: first)
        let account = try await restartAlone(after: first)
        let favorites = Loader<SearchResult>()
        await favorites.loadFavorites(from: account)
        let song = try #require(favorites.value?.tracks.first)
        #expect(account.stars.isStarred(song))
        await account.setStarred(song, false)
        #expect(!account.stars.isStarred(song))

        let show = AlbumModel("show")
        await show.load(from: account)
        await show.loadProgress(from: account)
        let episodes = try #require(show.loader.value?.show?.episodes)
        #expect(episodes.map { show.progress(of: $0, for: account) } == [nil, nil], "Nobody knows")
        await account.session.outbox.add(.position("e1", milliseconds: 150_000))
        await account.session.outbox.add(.play("e2"))
        await account.session.outbox.add(.position("e2", milliseconds: nil))
        #expect(episodes.map { show.progress(of: $0, for: account) }
            == [.started(fraction: 0.25, remaining: 450), .played])
        #expect(show.loader.isFromLastTime)
        #expect(show.canContinue)
    }

    @Test func aPageThatWasDownloadedOpensAndTellsTheDownloadsNothing() async throws {
        let first = try await signIn()
        let downloads = first.session.downloads
        try await until { downloads.canDownload }
        downloads.download(try #require(rainy.now.albums.first?.album))
        try await until { downloads.collection(.album("al1"))?.state == .finished }
        #expect(await downloads.write { _ in }.value)

        let account = try await restartAlone(after: first)
        try await until { account.session.downloads.collection(.album("al1")) != nil }
        let page = AlbumModel("al1")
        await page.load(from: account)
        #expect(page.loader.value?.detail.tracks.count == 2, "Nobody ever opened it")
        #expect(page.loader.note == .fromLastTime)
        #expect(!account.session.downloads.checks.contains { if case .album = $0 { true } else { false } })
    }

    @Test func theListOfPlaylistsFromLastTimeClosesNoPage() async throws {
        let first = try await signIn()
        await first.loadPlaylists()
        #expect(first.knownPlaylists?.map(\.id) == ["p1"])
        let account = try await restartAlone(after: first)
        await account.loadPlaylists()
        #expect(account.playlists.value?.map(\.id) == ["p1"])
        #expect(account.knownPlaylists == nil)
        rainy.server.isOffline = false
        await account.delete(try #require(account.playlists.value?.first))
        #expect(account.playlists.value?.isEmpty == true)
        #expect(account.knownPlaylists == nil, "The rest of the list is still from last time")
        await account.loadPlaylists()
        #expect(account.knownPlaylists?.isEmpty == true)
    }

    // MARK: Home

    @Test func aMixFromYesterdayIsNoSuggestion() async throws {
        let first = try await signIn()
        _ = await HomeModel().loadMixes(at: friday, in: tokyo, from: first)
        let account = try await restartAlone(after: first)
        let home = HomeModel()
        let next = await home.loadMixes(at: friday + 86_400, in: tokyo, from: account)
        #expect(home.suggestion(.daily) == nil)
        #expect(home.mix(.daily).value != nil, "Its page still has it")
        #expect(home.suggestion(.weekly) != nil)
        #expect(next == friday + 86_400 + HomeModel.retryDelay)
    }

    @Test func otherRandomAlbumsAreTheLastOnes() async throws {
        let first = try await signIn()
        let home = HomeModel()
        await home.loadShelves(from: first)
        rainy.change { $0.answers["/api/home"] = #"{"random": [{"id": "al9"}]}"# }
        await home.reshuffle(from: first)
        let account = try await restartAlone(after: first)
        let next = HomeModel()
        await next.loadShelves(from: account)
        #expect(next.shelves.value?.random.map(\.id) == ["al9"])
    }

    // MARK: Long lists

    @Test func aLongListGoesOnWhereTheServerIsBack() async throws {
        var songs = (0..<250).map { Track(id: EntityID("t\($0)")) }
        offer(songs)
        let first = try await signIn()
        let before = PagedList<Track, TrackQuery>()
        await before.load(self.songs, from: first)
        await before.loadMore()
        #expect(before.items.count == 200)

        let account = try await restartAlone(after: first)
        let list = PagedList<Track, TrackQuery>()
        await list.load(self.songs, from: account)
        #expect(list.items.map(\.id) == songs.prefix(100).map(\.id))
        #expect(list.hasMore)
        await list.loadMore()
        #expect(list.items.count == 100)
        #expect(list.note == .fromLastTime)

        // One is gone in the meantime, and one is new.
        songs.remove(at: 3)
        songs.insert(Track(id: "new"), at: 120)
        offer(songs)
        rainy.server.isOffline = false
        await list.loadMore()
        #expect(list.items.map(\.id) == songs.prefix(200).map(\.id))
        await list.loadMore()
        #expect(list.items.map(\.id) == songs.map(\.id))
        #expect(!list.hasMore)
        #expect(list.note == nil)
    }

    private func offer(_ songs: [Track]) {
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == "/api/tracks" else { return false }
                try await reply.send(json: FakeRainy.page(songs, for: request))
                return true
            }
        }
    }

    @Test func aRandomOrderShowsTheLastOne() async throws {
        let first = try await signIn()
        await PagedList<Album, AlbumQuery>().load(AlbumSort.random.query(.ascending, seed: 1), from: first)
        let account = try await restartAlone(after: first)
        let list = PagedList<Album, AlbumQuery>()
        await list.load(AlbumSort.random.query(.ascending, seed: 2), from: account)
        #expect(list.items.map(\.id) == ["al1"])
        #expect(list.note == .fromLastTime)
    }

    @Test func theLettersHaveEveryArtist() async throws {
        rainy.change { state in
            state.artists = (0..<1500).map { number in
                var artist = Artist(id: EntityID("ar\(number)"))
                (artist.name, artist.indexKey) = (String(format: "%04d", number), "#")
                return artist
            }
        }
        let first = try await signIn()
        await ArtistsModel().load(artists, from: first)
        await ArtistsModel().load(ArtistSort.albumCount.query(.descending), from: first)
        let account = try await restartAlone(after: first)
        let model = ArtistsModel()
        await model.load(artists, from: account)
        guard case .letters(let sections)? = model.content else {
            Issue.record("There are no letters")
            return
        }
        #expect(sections.map(\.artists.count) == [1500])
        #expect(model.note == .fromLastTime)

        // Another order was open, too, and a third one was not.
        await model.load(ArtistSort.albumCount.query(.descending), from: account)
        #expect(model.content == .list)
        #expect(model.list.items.count == 100)
        #expect(model.note == .fromLastTime)
        await model.load(ArtistSort.name.query(.descending), from: account)
        #expect(model.content == .list)
        #expect(model.note == .fromLastTime)
        #expect(model.error != nil)
    }

    // MARK: Lyrics

    @Test func aSongThatLostItsLyricsHasNoneLater() async throws {
        let entry = QueueEntry(FakeRainy.tracks[0].with(id: "s1"))
        let first = try await signIn()
        await Loader<LyricSheet>().load(entry, from: first)
        await first.session.close()
        rainy.change { $0.answers["/api/lyrics/s1"] = nil }
        let second = try await signIn()
        let lyrics = Loader<LyricSheet>()
        await lyrics.load(entry, from: second)
        #expect(lyrics.value?.isEmpty == true)
        #expect(!lyrics.isFromLastTime)
        #expect(await second.lastLyrics(of: entry) == nil)
    }
}

private extension Track {
    func with(id: Track.ID) -> Track {
        var track = self
        track.id = id
        return track
    }
}
