import Foundation
import LoopbackServer
import RainyAPI
import RainyPlayer
import RainyStore
import Synchronization
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyScreens

@Suite(.ownDirectory)
@MainActor
struct AlbumModelTests {
    private let rainy: FakeRainy
    private let account: Account
    private let engine = StubEngine()
    private let model = AlbumModel("s1")

    init() async throws {
        rainy = try await FakeRainy()
        account = try await .signedIn(to: rainy, engine: engine)
    }

    /// A show whose episodes `e1`, `e2`, … are ten minutes long and came out on one day after the other.
    private func offerShow(of count: Int, _ change: @Sendable (inout [Track]) -> Void = { _ in }) {
        var tracks = (1...count).map { number in
            var track = Track(id: Track.ID("e\(number)"))
            (track.duration, track.program) = (600, true)
            track.date = count > 28 ? "" : "2024-02-\(number)"
            return track
        }
        change(&tracks)
        var album = Album(id: "s1")
        album.program = true
        let show = FakeRainy.SharedAlbum(album: album, tracks: tracks)
        rainy.change { $0.albums = [show] }
    }

    private func load() async {
        await model.load(from: account)
        await model.loadProgress(from: account)
    }

    private var episodes: [Track] { model.loader.value?.show?.episodes ?? [] }
    private var progress: [EpisodeProgress?] { episodes.map { model.progress(of: $0, for: account) } }
    private var playing: String? { account.player.current?.track?.id.rawValue }

    // MARK: Where the show goes on

    @Test func aNewShowStartsAtItsFirstEpisode() async {
        offerShow(of: 3) { $0.swapAt(0, 2) }
        account.player.setShuffled(true)
        await load()
        #expect(!model.isStarted(for: account))
        #expect(progress == [.new, .new, .new])
        model.continueShow(with: account)
        #expect(account.player.queue.compactMap(\.track?.id) == ["e1", "e2", "e3"])
        #expect(playing == "e1")
        #expect(!account.player.isShuffled)
    }

    @Test func aStartedShowGoesOnAtTheFirstEpisodeThatIsNotFinished() async {
        offerShow(of: 4) {
            $0[0].playCount = 1
            // Without its file, nobody can finish it.
            $0[1].missing = true
            $0[2].playCount = 2
        }
        rainy.change { $0.bookmarks = ["e3": 150_000] }
        await load()
        #expect(model.isStarted(for: account))
        #expect(progress == [.played, .new, .started(fraction: 0.25, remaining: 450), .new])
        model.continueShow(with: account)
        #expect(playing == "e3")
        #expect(account.player.queue.compactMap(\.track?.id) == ["e1", "e3", "e4"])
    }

    @Test func untilTheServerToldNobodyKnowsWhereTheShowGoesOn() async throws {
        offerShow(of: 1)
        await model.load(from: account)
        #expect(!model.canContinue)
        #expect(progress == [nil])
        #expect(!model.isStarted(for: account))
        await model.loadProgress(from: account)
        #expect(model.canContinue)
    }

    @Test func aShowStillPlaysWhenTheServerDoesNotTell() async {
        offerShow(of: 2) { $0[0].playCount = 1 }
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == "/api/bookmarks" else { return false }
                try await reply.send(500)
                return true
            }
        }
        await load()
        #expect(model.canContinue)
        model.continueShow(with: account)
        #expect(playing == "e2")
    }

    /// The ids are in the URL, and proxies do not take a long one.
    @Test func positionsAreAskedForAHundredAtATime() async {
        offerShow(of: 250)
        rainy.change { $0.bookmarks = ["e1": 60_000, "e100": 60_000, "e101": 60_000, "e250": 60_000] }
        let sizes = Mutex<[Int]>([])
        rainy.change {
            $0.intercept = { request, _ in
                if let ids = request.query["trackIds"] { sizes.withLock { $0.append(ids.split(separator: ",").count) } }
                return false
            }
        }
        await load()
        #expect(sizes.withLock { $0 } == [100, 100, 50])
        let started = episodes.filter { model.progress(of: $0, for: account) != .new }
        #expect(started.map(\.id) == ["e1", "e100", "e101", "e250"])
    }

    // MARK: Listening

    @Test func theProgressFollowsThePlayer() async throws {
        offerShow(of: 2)
        account.session.enterForeground()
        await load()
        let version = model.progressVersion(for: account)
        model.continueShow(with: account)
        // The player asks where the listener stopped, and then loads.
        try await until { engine.isLoaded }
        engine.report(.playing(at: 0))
        account.player.seek(to: 300)
        try await until { model.progressVersion(for: account) != version }
        await model.loadProgress(from: account)
        #expect(progress == [.started(fraction: 0.5, remaining: 300), .new])
        #expect(rainy.count("GET /api/albums/s1") == 1, "A position says nothing about the album")

        // The player removes the position of an episode that is nearly over.
        account.player.seek(to: 590)
        try await until { rainy.now.bookmarks.isEmpty && account.session.progress.positions == 2 }
        await model.loadProgress(from: account)
        #expect(progress == [.new, .new])
    }

    @Test func anEpisodeIsPlayedOnceTheServerTookThePlay() async throws {
        offerShow(of: 1)
        account.session.enterForeground()
        await load()
        await account.session.outbox.add(.play("e1"))
        try await until { account.session.progress.plays == 1 }
        #expect(progress == [.played], "Before the server is asked again")
        await model.loadProgress(from: account)
        #expect(progress == [.played])
        await model.loadProgress(from: account)
        #expect(rainy.count("GET /api/albums/s1") == 2)
    }

    @Test func withoutAConnectionTheShowGoesOnWhereTheListenerWas() async {
        offerShow(of: 4) { $0[0].playCount = 1 }
        rainy.change { $0.bookmarks = ["e2": 150_000, "e4": 60_000] }
        await load()
        rainy.server.isOffline = true
        // The rest of the second episode, then a part of the third.
        await account.session.outbox.add(.play("e2"))
        await account.session.outbox.add(.position("e2", milliseconds: nil))
        await account.session.outbox.add(.position("e3", milliseconds: 300_000))
        let expected: [EpisodeProgress?] = [
            .played, .played, .started(fraction: 0.5, remaining: 300), .started(fraction: 0.1, remaining: 540),
        ]
        #expect(progress == expected)
        model.continueShow(with: account)
        #expect(playing == "e3")
        #expect(account.session.progress == ListeningProgress(), "The server does not know")

        // A try that began without the server would be the one the next line waits for.
        await account.session.outbox.flush()
        rainy.server.isOffline = false
        await account.session.outbox.flush()
        #expect(progress == expected)
        await load()
        #expect(progress == expected)
        #expect(rainy.now.bookmarks == ["e3": 300_000, "e4": 60_000])
    }

    /// The show was loaded, and the positions were not.
    @Test func whatWasHeardHereShowsBeforeTheServerTold() async {
        offerShow(of: 2)
        await model.load(from: account)
        rainy.server.isOffline = true
        await account.session.outbox.add(.position("e2", milliseconds: 300_000))
        #expect(progress == [nil, .started(fraction: 0.5, remaining: 300)])
        #expect(model.isStarted(for: account))
    }

    @Test func pullingDownAsksForEverythingAgain() async {
        offerShow(of: 1)
        await load()
        rainy.change { $0.bookmarks = ["e1": 300_000] }
        await model.reload(from: account)
        #expect(progress == [.started(fraction: 0.5, remaining: 300)])
    }

    // MARK: Other albums

    @Test func anAlbumOfSongsHasNoProgress() async {
        rainy.change { $0.albums = [.init(album: Album(id: "s1"), tracks: FakeRainy.tracks)] }
        await load()
        #expect(model.loader.value?.detail.tracks.count == 4)
        #expect(model.loader.value?.show == nil)
        #expect(!model.canContinue)
        #expect(rainy.count("GET /api/bookmarks") == 0)
    }

    @Test func aShowPlaysInItsOrderFromAMenuToo() async {
        offerShow(of: 3) { $0.reverse() }
        await account.play(.album("s1"), shuffled: false)
        #expect(account.player.queue.compactMap(\.track?.id) == ["e1", "e2", "e3"])
    }
}
