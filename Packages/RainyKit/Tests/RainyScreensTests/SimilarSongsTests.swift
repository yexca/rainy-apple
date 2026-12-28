import Foundation
import LoopbackServer
import RainyModel
import RainyPlayer
import Synchronization
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyScreens

@Suite(.ownDirectory)
@MainActor
struct SimilarSongsTests {
    private struct Question: Decodable {
        var seeds: [String]
        var exclude: [String]
        var limit: Int
    }

    private let rainy: FakeRainy
    private let account: Account

    init() async throws {
        rainy = try await FakeRainy()
        account = try await .signedIn(to: rainy)
    }

    private func answer(_ songs: [String], after gate: AsyncStream<Never>? = nil) {
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == "/api/recommend/mix" else { return false }
                if let gate { for await _ in gate {} }
                try await reply.send(json: "[\(songs.map { #"{"id": "\#($0)"}"# }.joined(separator: ","))]")
                return true
            }
        }
    }

    private var queued: [String] { account.player.queue.compactMap(\.track?.id.rawValue) }

    @Test func theSongPlaysBeforeTheOnesLikeIt() async throws {
        answer(["s1", "s2"])
        account.player.setShuffled(true)
        await account.playSimilar(to: FakeRainy.tracks[0])
        #expect(queued == ["t1", "s1", "s2"])
        #expect(account.player.currentIndex == 0)
        #expect(account.player.isPlaying)
        #expect(!account.player.isShuffled)
        let request = try #require(rainy.server.requests.last { $0.path == "/api/recommend/mix" })
        let question = try JSONDecoder().decode(Question.self, from: request.body)
        #expect(question.seeds == ["t1"])
        #expect(question.exclude == ["t1"])
        #expect(question.limit == 50)
    }

    @Test func aSongThatPlaysGoesOn() async throws {
        answer(["s1", "s2"])
        account.play(FakeRainy.tracks, from: 1)
        let entry = try #require(account.player.current)
        await account.playSimilar(to: FakeRainy.tracks[1])
        #expect(queued == ["t1", "t2", "s1", "s2"])
        #expect(account.player.current?.id == entry.id)
        #expect(account.player.isPlaying)
    }

    @Test func aSongInsideTheFileGoesOn() async throws {
        answer(["s1"])
        let segments = (1...2).map { TrackSegment(position: $0, startMs: 0, endMs: 1000) }
        account.play(segments.map { QueueEntry($0, of: FakeRainy.tracks[0]) })
        let entry = try #require(account.player.current)
        await account.playSimilar(to: FakeRainy.tracks[0])
        #expect(queued == ["t1", "s1"])
        #expect(account.player.current?.id == entry.id)
    }

    @Test func withoutSuchSongsTheQueueStays() async {
        answer([])
        account.play(FakeRainy.tracks, from: 0)
        await account.playSimilar(to: FakeRainy.tracks[0])
        #expect(queued == ["t1", "t2", "t3", "t4"])
        #expect(account.notice?.kind == .nothingSimilar)
    }

    @Test func aLaterChoiceWins() async throws {
        let (gate, open) = AsyncStream<Never>.makeStream()
        answer(["s1"], after: gate)
        let slow = Task { await account.playSimilar(to: FakeRainy.tracks[0]) }
        try await until { rainy.count("POST /api/recommend/mix") == 1 }
        account.play(FakeRainy.tracks, from: 2)
        open.finish()
        await slow.value
        #expect(queued == ["t1", "t2", "t3", "t4"])
    }

    @Test func onlyMusicHasSongsLikeIt() {
        var episode = FakeRainy.tracks[0]
        episode.program = true
        var missing = FakeRainy.tracks[0]
        missing.missing = true
        #expect(account.offersSimilar(to: FakeRainy.tracks[0]))
        #expect(!account.offersSimilar(to: episode))
        #expect(!account.offersSimilar(to: missing))
        account.player.networkChanged(isAvailable: false)
        #expect(!account.offersSimilar(to: FakeRainy.tracks[0]))
    }
}
