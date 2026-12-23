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

@MainActor
final class AccountTests {
    private let rainy: FakeRainy
    private let account: Account
    private let directory = FileManager.default.temporaryDirectory.appending(path: "RainyScreens-\(UUID().uuidString)")

    init() async throws {
        rainy = try await FakeRainy()
        account = Account(AccountSession(
            APIClient(try rainy.credential()), in: MemoryCredentials(), directory: directory, engine: StubEngine(),
            controls: StubControls()
        ))
        await account.session.restoring.value
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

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

    @Test func aCollectionThatCannotBeLoadedSaysSo() async {
        await account.play(.playlist("gone"), shuffled: false)
        guard case .failed(.server(status: 404, _, _)) = account.notice?.kind else {
            return #expect(Bool(false), "\(String(describing: account.notice))")
        }
    }

    // MARK: Stars

    @Test func aStarReachesTheServerAndTheQueue() async {
        answer(["POST /api/star": ""])
        account.play(FakeRainy.tracks)
        await account.setStarred(FakeRainy.tracks[0], true)
        #expect(rainy.count("POST /api/star") == 1)
        #expect(account.stars.isStarred(FakeRainy.tracks[0]))
        #expect(account.player.queue.first { $0.track?.id == "t1" }?.track?.isStarred == true)
        #expect(account.notice == nil)
    }

    @Test func aStarTheServerRefusesIsUndone() async {
        await account.setStarred(FakeRainy.tracks[0], true)
        #expect(!account.stars.isStarred(FakeRainy.tracks[0]))
        #expect(account.notice != nil)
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

    // MARK: Lyrics

    @Test func aSongWithoutLyricsHasAnEmptySheet() async throws {
        let sheet = try await account.lyrics(of: QueueEntry(FakeRainy.tracks[0]))
        #expect(sheet.isEmpty)
    }
}
