import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

struct QueueEntryTests {
    @Test func theSameTrackTwiceIsTwoEntries() {
        let song = track("a")
        #expect(QueueEntry(song) != QueueEntry(song))
    }

    @Test func aSegmentHasItsOwnTextsAndFallsBackToItsTrack() {
        let file = track("file", duration: 3600) { $0.album = "Live" }
        let segment = TrackSegment(position: 1, startMs: 0, endMs: 60_000, title: "Song", artist: "Guest")
        let named = QueueEntry(segment, of: file)
        #expect(named.title == "Song")
        #expect(named.artist == "Guest")
        #expect(named.album == "Live")
        #expect(named.duration == 60)

        let bare = QueueEntry(TrackSegment(position: 2, startMs: 0, endMs: 60_000), of: file)
        #expect(bare.title == "file")
        #expect(bare.artist == "Artist of file")
    }

    @Test func aSongInsideAnEpisodeIsNoEpisode() {
        #expect(QueueEntry(episode("e")).isEpisode)
        #expect(!song(inside: episode("e")).isEpisode)
    }

    @Test func timesOfASegmentCountFromItsStart() {
        let entry = song()
        #expect(entry.entryTime(660) == 60)
        #expect(entry.fileTime(60) == 660)
        // The engine reports a boundary a little early or late.
        #expect(entry.entryTime(599.9) == 0)
        #expect(entry.entryTime(840.1) == 240)
        #expect(QueueEntry(track("a")).entryTime(42) == 42)
    }

    @Test func theServersPositionMeansNothingOutsideTheSegment() {
        #expect(song().restored(serverPosition: 660) == 60)
        #expect(song().restored(serverPosition: 30) == 0)
        #expect(song().restored(serverPosition: 900) == 0)
    }

    @Test(arguments: [(-3, 0), (0, 0), (100, 100), (178.5, 178.5), (179.5, 179), (500, 179)])
    func playbackNeverStartsInTheLastSecond(position: TimeInterval, expected: TimeInterval) {
        #expect(QueueEntry(track("a", duration: 180)).playable(position) == expected)
    }

    @Test func entriesReadBackTheSame() throws {
        for entry in [QueueEntry(track("a")), suggestion("b"), song(), station()] {
            let stored = try JSONEncoder().encode(entry)
            #expect(try JSONDecoder().decode(QueueEntry.self, from: stored) == entry)
        }
    }
}
