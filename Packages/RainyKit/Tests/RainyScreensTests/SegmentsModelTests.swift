import Foundation
import RainyAPI
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyScreens

@MainActor
final class SegmentsModelTests {
    private let account: Account
    private let model: SegmentsModel
    private let directory = URL.forOneTest

    init() async throws {
        let rainy = try await FakeRainy()
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == "/api/tracks/t1/segments" else { return false }
                try await reply.send(json: """
                    [{"position": 1, "startMs": 0, "endMs": 60000, "title": "Opening"},
                     {"position": 2, "startMs": 60000, "endMs": 90000, "title": "Middle (Instrumental)"},
                     {"position": 3, "startMs": 90000, "endMs": 180000, "title": "End"}]
                    """)
                return true
            }
        }
        account = try await .signedIn(to: rainy, directory: directory)
        model = SegmentsModel(FakeRainy.tracks[0])
        await model.load(from: account)
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    private var player: PlayerStore { account.player }
    private var queued: [Int?] { player.queue.map { $0.segment?.position } }

    @Test func aSongPlaysWithAllOthersInTheirOrder() throws {
        let segments = try #require(model.loader.value)
        player.setShuffled(true)
        model.toggle(segments[1], with: account)
        #expect(queued == [1, 2, 3])
        #expect(player.currentIndex == 1)
        #expect(!player.isShuffled)
        #expect(segments.map { model.isCurrent($0, in: player) } == [false, true, false])
    }

    @Test func theSongThatPlaysIsPausedAndGoesOn() throws {
        let segments = try #require(model.loader.value)
        model.toggle(segments[2], with: account)
        let queue = player.queue
        model.toggle(segments[2], with: account)
        #expect(!player.isPlaying)
        #expect(model.isCurrent(segments[2], in: player))
        model.toggle(segments[2], with: account)
        #expect(player.isPlaying)
        #expect(player.queue == queue)
    }

    @Test func onlyTheSongOfThisFileIsMarked() throws {
        let segment = try #require(model.loader.value?.first)
        account.play([FakeRainy.tracks[0]])
        #expect(!model.isCurrent(segment, in: player), "The whole file is no song of it")
        player.play([QueueEntry(segment, of: FakeRainy.tracks[1])])
        #expect(!model.isCurrent(segment, in: player))
    }

    @Test func allSongsArePlayedOrQueued() {
        player.settings.skipsInstrumentals = false
        account.play([FakeRainy.tracks[3]])
        model.addToQueue(with: account)
        #expect(queued == [nil, 1, 2, 3])
        #expect(account.notice?.kind == .addedToQueue)
        model.playAll(with: account)
        #expect(queued == [1, 2, 3])
        #expect(player.currentIndex == 0)
    }

    @Test func nothingIsPlayedBeforeTheSongsAreThere() {
        SegmentsModel(FakeRainy.tracks[1]).playAll(with: account)
        #expect(player.queue.isEmpty)
        #expect(account.notice?.kind == .nothingToPlay)
    }
}
