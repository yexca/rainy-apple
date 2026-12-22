import Foundation
import RainyModel
import Testing

/// Reads answers recorded from Rainy v0.4.4, so a model that no longer matches the server fails here.
struct ServerAnswerTests {
    @Test func tracks() throws {
        let page = try answer("tracks", as: Page<Track>.self)
        #expect(page.total == 11)
        #expect(page.items.count == 11)

        let song = try #require(page.items.first { $0.title == "Rain One" })
        #expect(song.artist == "The Rainy Days")
        #expect(song.artists.map(\.name) == ["The Rainy Days"])
        #expect(song.albumId == "e4767703180573114b7fcc")
        #expect(song.genres == ["Pop", "Rock"])
        #expect(song.duration == 40)
        #expect(song.suffix == "flac")
        #expect(song.rgTrackGain == -3.5)
        #expect(song.rgAlbumGain == nil)
        #expect(song.hasLyrics)
        #expect(!song.isStarred)
        #expect(song.playedAt == nil)
        #expect(song.createdAt != nil)

        #expect(page.items.filter(\.program).map(\.title) == ["Fronts"])
        #expect(page.items.first { $0.title == "Live Mix" }?.segmentCount == 3)
    }

    @Test func albumWithItsTracks() throws {
        let detail = try answer("album", as: AlbumDetail.self)
        #expect(detail.album.name == "Blue Skies")
        #expect(detail.album.releaseDate == "2020-05-04")
        #expect(detail.tracks.count == 4)
        #expect(detail.tracks.first?.isStarred == true)
        #expect(detail.discs == [1])
        #expect(!detail.coverIsDisc)
    }

    @Test func artistWithTheirAlbums() throws {
        let detail = try answer("artist", as: ArtistDetail.self)
        #expect(detail.artist.name == "The Rainy Days")
        #expect(detail.artist.indexKey == "R")
        #expect(detail.albums.map(\.name) == ["Blue Skies"])
        #expect(!detail.topTracks.isEmpty)
        #expect(detail.names == nil)
    }

    @Test func browsing() throws {
        #expect(try answer("albums", as: Page<Album>.self).total == 5)
        #expect(try answer("artists", as: Page<Artist>.self).items.contains { $0.name == "Sine Wave" })
        #expect(try answer("artistIndex", as: [ArtistLetter].self).map(\.count).reduce(0, +) == 4)
        #expect(try answer("genres", as: [Genre].self).map(\.name).sorted() == ["Electronic", "Pop", "Rock"])
        #expect(try answer("search", as: SearchResult.self).albums.map(\.name) == ["Blue Skies"])
        #expect(try answer("home", as: Home.self).stats?.albums == 4)
        #expect(try answer("radios", as: [RadioStation].self).map(\.name) == ["Test Tone"])
        #expect(try answer("playlists", as: [Playlist].self).map(\.ownerName) == ["listener"])
        #expect(try answer("playlist", as: Playlist.self).songCount == 1)
    }

    @Test func playbackState() throws {
        let queue = try answer("queue", as: ServerQueue.self)
        #expect(queue.trackIds.count == 3)
        #expect(queue.segments == [0, 2, 0])
        #expect(queue.currentIndex == 1)
        #expect(queue.currentId == queue.trackIds[1])
        #expect(queue.positionMs == 35_000)
        #expect(queue.changedBy == "web")
        #expect(queue.tracks.map(\.id) == queue.trackIds)

        let segments = try answer("segments", as: [TrackSegment].self)
        #expect(segments.map(\.position) == [1, 2, 3])
        #expect(segments.map(\.title) == ["Opening", "Middle", ""])
        #expect(segments[1].start == 30)
        #expect(segments[1].end == 60)

        #expect(try answer("bookmarks", as: [Bookmark].self).map(\.positionMs) == [61_000])
        #expect(try answer("loudness", as: Loudness.self) == Loudness(gain: 3.9, peak: 0.08810488730080136))
    }

    @Test func showsWithProgress() throws {
        let show = try #require(try answer("programs", as: [ProgramShow].self).first)
        #expect(show.album.name == "Weather Talk")
        #expect(show.album.program)
        #expect(show.episodes == 1)
        #expect(show.inProgress == 1)
        #expect(show.activityAt != nil)
    }

    @Test func lyrics() throws {
        let lyrics = try answer("lyrics", as: Lyrics.self)
        #expect(lyrics.synced)
        #expect(lyrics.source == .lrc)
        #expect(lyrics.lines.map(\.start) == [900, 900, 5400])
        #expect(lyrics.lines.map(\.text) == ["first line", "第一行", "second line"])
    }

    @Test func account() throws {
        let status = try answer("status", as: AuthStatus.self)
        #expect(status.initialized)
        #expect(status.user?.username == "listener")
        #expect(status.user?.canDownload == true)
        #expect(status.mayDownload)
        #expect(!status.demo)
    }

    @Test func listening() throws {
        let play = try #require(try answer("history", as: Page<Play>.self).items.first)
        #expect(play.title == "Rain One")
        #expect(play.playedAt == Date(millisecondsSince1970: 1_766_300_000_000))
        #expect(play.track?.id == play.trackId)

        let report = try answer("report", as: ListeningReport.self)
        #expect(report.bucket == .week)
        #expect(report.totals?.plays == 1)
        #expect(report.previous == nil)
        #expect(report.clock.count == 7)
        #expect(report.topTracks.first?.track?.title == "Rain One")
    }

    @Test func recommendations() throws {
        #expect(try !answer("daily", as: DailyMix.self).tracks.isEmpty)
        #expect(try !answer("weekly", as: WeeklyMix.self).tracks.isEmpty)
        #expect(try !answer("picks", as: SongPicks.self).quick.isEmpty)
    }
}

private func answer<Model: Decodable>(_ name: String, as type: Model.Type) throws -> Model {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode(type, from: Data(contentsOf: url))
}
