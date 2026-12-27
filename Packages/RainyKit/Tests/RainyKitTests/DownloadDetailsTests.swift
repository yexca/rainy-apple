import Foundation
import RainyAPI
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyStore

/// What goes with a song, for the time without the server.
@Suite(.ownDirectory)
@MainActor
struct DownloadDetailsTests {
    private let rainy: FakeRainy
    private let segments = [TrackSegment(position: 1, startMs: 0, endMs: 1000, title: "First")]

    init() async throws {
        rainy = try await FakeRainy()
        rainy.change { [segments] in
            $0.albums = [FakeRainy.album("a1", ["s1", "s2"]) { track in
                (track.hasLyrics, track.segmentCount, track.coverArt) = (true, 1, "c-\(track.id)")
                track.updatedAt = Date(millisecondsSince1970: 1_700_000_000_000)
            }]
            $0.albums[0].album.coverArt = "c-album"
            $0.music.lyrics = ["s1": "Rain", "s2": "Sun"]
            $0.music.segments = ["s1": segments, "s2": segments]
            for id in ["s1", "s2", "album"] { $0.music.pictures["c-\(id)"] = Data("picture \(id)".utf8) }
            $0.music.loudness = ["s1": Loudness(gain: -5, peak: 0.5), "s2": Loudness(gain: -7, peak: 0.7)]
        }
    }

    private func started() async throws -> DownloadRun {
        let run = try DownloadRun(rainy)
        try await run.start()
        return run
    }

    private func picture(_ id: String, _ run: DownloadRun) async -> Data? {
        guard let file = try? await run.store.value.cover(id) else { return nil }
        return try? Data(contentsOf: file)
    }

    @Test func everythingAboutASongComesWithIt() async throws {
        let run = try await started()
        run.downloads.download(Album(id: "a1"))
        try await run.finish()
        #expect(await run.downloads.kept(.lyrics(of: "s1"), for: "s1")?.raw == "Rain")
        #expect(await run.downloads.kept(.segments(of: "s2"), for: "s2") == segments)
        for id in ["s1", "s2", "album"] { #expect(await picture("c-\(id)", run) == Data("picture \(id)".utf8)) }
        #expect(rainy.count("GET /api/loudness/s1") == 0, "Nobody wants to know")
        await run.end()

        // Once is enough.
        let count = rainy.requests.count { $0.contains("lyrics") || $0.contains("cover") || $0.contains("segments") }
        let next = try await started()
        try await next.finish()
        #expect(rainy.requests.count { $0.contains("lyrics") || $0.contains("cover") || $0.contains("segments") }
            == count)
        #expect(await next.downloads.kept(.lyrics(of: "s1"), for: "s1")?.raw == "Rain")
        next.downloads.remove(.album("a1"))
        #expect(await next.downloads.write { _ in }.value)
        #expect(await picture("c-s1", next) == nil)
        #expect(await picture("c-album", next) == nil)
        #expect(try await next.store.value.snapshot(of: Endpoint.lyrics(of: "s1").key) == nil)
        await next.end()
    }

    @Test func aSongWithoutThemIsAsGood() async throws {
        rainy.change {
            ($0.music.lyrics, $0.music.segments, $0.music.pictures) = ([:], [:], [:])
        }
        let run = try await started()
        run.downloads.download(Album(id: "a1"))
        try await run.finish()
        #expect(run.downloads.collection(.album("a1"))?.finishedCount == 2)
        #expect(await run.downloads.kept(.lyrics(of: "s1"), for: "s1") == nil)
        await run.end()
    }

    /// The server fails with one picture every time.
    @Test func aPictureThatNeverComesHoldsUpNothing() async throws {
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == "/api/cover/c-s1" else { return false }
                try await reply.send(500)
                return true
            }
        }
        let run = try await started()
        run.downloads.download(Album(id: "a1"))
        try await run.tryAgain { run.downloads.isDone }
        #expect(rainy.count("GET /api/cover/c-s1") == 3)
        #expect(await run.downloads.kept(.lyrics(of: "s1"), for: "s1")?.raw == "Rain")
        #expect(await run.downloads.kept(.lyrics(of: "s2"), for: "s2")?.raw == "Sun")
        for id in ["s2", "album"] { #expect(await picture("c-\(id)", run) != nil) }

        rainy.change { $0.intercept = nil }
        try await run.tryAgain { !run.downloads.isWaiting }
        run.time.pass(900)
        run.downloads.libraryChanged()
        try await run.finish()
        #expect(await picture("c-s1", run) == Data("picture s1".utf8), "The next round tries again")
        await run.end()
    }

    @Test func aLostConnectionOnlyDelaysThem() async throws {
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path.hasPrefix("/api/lyrics/") else { return false }
                try await reply.send(502)
                return true
            }
        }
        let run = try await started()
        run.downloads.download(Album(id: "a1"))
        try await run.tryAgain { run.downloads.collection(.album("a1"))?.finishedCount == 2 }
        await run.end()

        rainy.change { $0.intercept = nil }
        let next = try await started()
        try await next.finish()
        #expect(await next.downloads.kept(.lyrics(of: "s1"), for: "s1")?.raw == "Rain")
        #expect(await next.downloads.kept(.lyrics(of: "s2"), for: "s2")?.raw == "Sun")
        await next.end()
    }

    /// Nothing would ever remove what is kept for a song after the song.
    @Test(arguments: ["/api/lyrics/s1", "/api/cover/c-s1", "/api/cover/c-album"])
    func whatComesTooLateIsNotKept(_ path: String) async throws {
        let (gate, open) = AsyncStream<Never>.makeStream()
        rainy.change {
            $0.intercept = { request, _ in
                if request.path == path { for await _ in gate {} }
                return false
            }
        }
        let run = try await started()
        run.downloads.download(Album(id: "a1"))
        try await until { rainy.requests.contains { $0.hasPrefix("GET \(path)") } }
        run.downloads.removeAll()
        open.finish()
        try await run.finish()
        #expect(try await run.store.value.snapshot(of: Endpoint.lyrics(of: "s1").key) == nil)
        for id in ["s1", "s2", "album"] { #expect(await picture("c-\(id)", run) == nil) }
        await run.end()
    }

    @Test func newTagsBringNewDetails() async throws {
        let run = try await started()
        run.downloads.download(Album(id: "a1"))
        try await run.finish()
        rainy.change {
            $0.albums[0].tracks[0].updatedAt = Date(millisecondsSince1970: 1_700_000_001_000)
            $0.albums[0].tracks[0].coverArt = "c-new"
            $0.music.pictures["c-new"] = Data("new picture".utf8)
            $0.music.lyrics["s1"] = "Better rain"
        }
        run.time.pass(900)
        run.downloads.libraryChanged()
        try await run.finish()
        #expect(await run.downloads.kept(.lyrics(of: "s1"), for: "s1")?.raw == "Better rain")
        #expect(await picture("c-new", run) == Data("new picture".utf8))
        #expect(rainy.count("GET /api/lyrics/s2") == 1)
        #expect(rainy.ranges(of: "s1") == [""])
        await run.end()
    }

    /// The server measures a file as long as it takes. Whoever does not even out the volume has no use for that.
    @Test func loudnessIsMeasuredWhenItIsNeeded() async throws {
        rainy.change {
            $0.albums[0].tracks[1].rgTrackGain = -3
            $0.albums[0].tracks.append(FakeRainy.album("a1", ["s3"]).tracks[0])
        }
        let run = try await started()
        run.downloads.levelsLoudness = { true }
        run.downloads.download(Album(id: "a1"))
        try await run.finish()
        #expect(await run.downloads.kept(.loudness(of: "s1"), for: "s1") == Loudness(gain: -5, peak: 0.5))
        #expect(rainy.count("GET /api/loudness/s2") == 0, "Its tags say it")
        #expect(rainy.count("GET /api/loudness/s3") == 1, "The server was busy, so it goes without")
        #expect(run.downloads.pause == nil)
        await run.end()
    }
}
