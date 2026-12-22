import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

/// 10,000 entries are the most the server keeps. Nothing the listener does may hold up a frame for long, and an
/// algorithm that looks at every entry for every entry takes seconds here.
@MainActor
struct LargeQueueTests {
    private static let list = (0..<10_000).map { index in
        QueueEntry(track("track-with-a-long-id-\(index)", duration: index.isMultiple(of: 3) ? 900 : 200) {
            $0.title = index.isMultiple(of: 5) ? "Song \(index) (Instrumental)" : "Song \(index)"
        })
    }

    /// Counts the time this thread works, which does not depend on what else the machine does.
    private func expectQuick(
        _ name: String, milliseconds limit: Double = 500, sourceLocation: SourceLocation = #_sourceLocation,
        _ action: () -> Void
    ) {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        action()
        let time = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1_000_000
        #expect(time < limit, "\(name) took \(time) ms", sourceLocation: sourceLocation)
    }

    @Test func nothingTheListenerDoesTakesLong() {
        let list = Self.list
        let player = Player {
            $0.skipsLongTracks = true
            $0.skipsInstrumentals = true
            $0.isInfinite = true
        }
        player.send(.deviceQueue(nil))
        player.send(.serverQueue(nil))
        expectQuick("Play with skip rules") { player.start(list, at: 1) }
        #expect(player.queue.count < 6000)
        expectQuick("Put back") { player.send(.putBackLeftOutSongs) }
        #expect(player.queue.count == 10_000)
        expectQuick("Shuffle") { player.send(.setShuffled(true)) }
        expectQuick("Play next") { player.send(.playNext(songs("x"))) }
        expectQuick("Add") { player.send(.addToQueue(songs("y"))) }
        let half = Set(player.state.queue.entries.shuffled().prefix(5000).map(\.id))
        expectQuick("Move half") { player.send(.move(half, before: list[7].id)) }
        expectQuick("Update") { player.send(.update(list.compactMap(\.track))) }
        expectQuick("Unshuffle") { player.send(.setShuffled(false)) }
        expectQuick("Jump") { player.send(.jump(to: list[9000].id)) }
        player.signal(.playing(at: 0))
        expectQuick("Remove half") { player.send(.remove(half)) }
        expectQuick("Save") { _ = player.send(.enteredBackground) }
        expectQuick("Clear upcoming") { player.send(.clearUpcoming) }
    }

    @Test func playbackDoesNotDependOnTheLengthOfTheQueue() {
        let engine = FakeEngine()
        let store = PlayerStore(
            engine: engine, controls: FakeControls(), services: FakeServices(), archive: FakeArchive()
        )
        store.play(Self.list, startingAt: 1)
        expectQuick("1,000 events") {
            for _ in 1...500 {
                store.seek(to: 100)
                engine.signal(.playing(at: 100))
            }
        }
    }

    @Test func aLargeQueueIsWrittenAndReadInTheBackground() async {
        let directory = FileManager.default.temporaryDirectory.appending(path: "RainyPlayerTests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let archive = QueueFileArchive(directory: directory, delay: .zero)
        let queue = ArchivedQueue(entries: Self.list, originalOrder: Self.list.map(\.id))
        expectQuick("Hand over to the archive", milliseconds: 20) { archive.save(queue) }
        await archive.flush()
        #expect(await archive.load() == queue)
    }
}
