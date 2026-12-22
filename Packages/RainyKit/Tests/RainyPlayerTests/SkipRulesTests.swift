import RainyModel
import Testing
@testable import RainyPlayer

struct SkipRulesTests {
    private static let list = [
        song("a"), song("mix", 3600), song("a-inst", title: "a (Instrumental)"),
        song("b"), song("b-inst", title: "b -off vocal-"), song("live", 1200),
    ]
    private let rules = SkipRules(PlayerSettings())

    private static func song(_ id: String, _ duration: Double = 240, title: String? = nil) -> QueueEntry {
        QueueEntry(track(id, duration: duration) { $0.title = title ?? id })
    }

    // MARK: Leaving out

    @Test func matchingSongsAreLeftOutAndCounted() {
        let result = rules.apply(to: Self.list, picked: nil)
        #expect(result.entries.names == ["a", "b"])
        #expect(result.leftOut?.notice.long == 2)
        #expect(result.leftOut?.notice.instrumental == 2)
    }

    @Test func thePickedSongKeepsItsPlace() {
        let result = rules.apply(to: Self.list, picked: 3)
        #expect(result.entries.names == ["a", "b"])
        #expect(result.picked == 1)
    }

    @Test func pickingALongSongKeepsTheOtherLongOnes() {
        let result = rules.apply(to: Self.list, picked: 5)
        #expect(result.entries.names == ["a", "mix", "b", "live"])
        #expect(result.picked == 3)
        #expect(result.leftOut?.notice.long == 0)
        #expect(result.leftOut?.notice.instrumental == 2)
    }

    @Test func pickingAnInstrumentalKeepsTheOtherInstrumentals() {
        let result = rules.apply(to: Self.list, picked: 4)
        #expect(result.entries.names == ["a", "a-inst", "b", "b-inst"])
        #expect(result.picked == 3)
        #expect(result.leftOut?.notice.long == 2)
    }

    @Test func aRuleNeverLeavesNothing() {
        let versions = [Self.song("x1", title: "x (Inst.)"), Self.song("x2", title: "x (Karaoke)")]
        let same = rules.apply(to: versions, picked: nil)
        #expect(same.entries == versions)
        #expect(same.leftOut == nil)

        // The first rule leaves only an instrumental, which the second one then keeps.
        let mixed = [Self.song("long", 900), Self.song("y", title: "y (伴奏)")]
        let result = rules.apply(to: mixed, picked: nil)
        #expect(result.entries.names == ["y"])
        #expect(result.leftOut?.notice.instrumental == 0)
    }

    @Test func ofASongListedTwiceThePickedCopyIsMeant() {
        let list = [Self.song("s"), Self.song("t", title: "t (Instrumental)"), Self.song("s")]
        let result = rules.apply(to: list, picked: 2)
        #expect(result.picked.map { result.entries[$0].id } == list[2].id)
    }

    @Test func nothingIsLeftOutWhenTheSettingsAreOff() {
        var settings = PlayerSettings()
        settings.skipsLongTracks = false
        settings.skipsInstrumentals = false
        #expect(SkipRules(settings).apply(to: Self.list, picked: 1).entries == Self.list)
    }

    @Test(arguments: [(599.0, false), (600, true), (0, false)])
    func aSongIsLongFromTheLimitOn(duration: Double, isLong: Bool) {
        #expect(rules.isLong(Self.song("a", duration)) == isLong)
    }

    @Test func episodesAndStationsNeverMatch() {
        var instrumental = episode("e")
        instrumental.title = "Talk (Instrumental)"
        #expect(!rules.isLong(QueueEntry(instrumental)))
        #expect(!rules.isInstrumental(QueueEntry(instrumental)))
        #expect(!rules.isLong(station("x (Karaoke)")))
        #expect(!rules.isInstrumental(station("x (Karaoke)")))
    }

    @Test func aSegmentIsJudgedByItsOwnTitleAndLength() {
        let file = track("file (Instrumental)", duration: 3600)
        #expect(!rules.isLong(RainyPlayerTests.song(inside: file)))
        #expect(!rules.isInstrumental(RainyPlayerTests.song(inside: file)))
        let segment = TrackSegment(position: 1, startMs: 0, endMs: 60_000, title: "Song (Instrumental)")
        #expect(rules.isInstrumental(QueueEntry(segment, of: track("file"))))
    }

    // MARK: Putting back

    private static let all = [
        song("intro", title: "intro (Instrumental)"), song("a"), song("mix", 3600),
        song("a-inst", title: "a (Instrumental)"), song("b"),
    ]
    private var intro: QueueEntry { Self.all[0] }
    private var a: QueueEntry { Self.all[1] }
    private var b: QueueEntry { Self.all[4] }

    private func putBack(into queue: [QueueEntry], current: QueueEntry? = nil) throws -> [String] {
        let leftOut = try #require(rules.apply(to: Self.all, picked: nil).leftOut)
        let order = leftOut.putBack(into: queue.map(\.id), current: current?.id)
        return order.compactMap { id in (queue + Self.all).first { $0.id == id }?.name }
    }

    @Test func songsGoBackNextToTheOnesTheyFollowed() throws {
        let (before, after) = (Self.song("before"), Self.song("after"))
        #expect(try putBack(into: [before, a, b, after]) == ["before"] + Self.all.names + ["after"])
    }

    @Test func aRemovedNeighborIsReplacedByTheOneBeforeIt() throws {
        #expect(try putBack(into: [b]) == ["intro", "mix", "a-inst", "b"])
    }

    @Test func nothingGoesBackTwice() throws {
        #expect(try putBack(into: Self.all) == Self.all.names)
    }

    @Test func nothingGoesBeforeTheCurrentSong() throws {
        #expect(try putBack(into: [a, b], current: a) == ["a", "intro", "mix", "a-inst", "b"])
        // Shuffled around b: a, which two of them follow, now plays after it.
        #expect(try putBack(into: [b, a], current: b) == ["b", "intro", "a", "mix", "a-inst"])
        let played = Self.song("played")
        #expect(try putBack(into: [played, a, b], current: b) == ["played", "a", "b", "intro", "mix", "a-inst"])
    }

    @Test func anotherQueueIsLeftAlone() throws {
        #expect(try putBack(into: [Self.song("x")]) == ["x"])
    }

    @Test func bothOrdersGetThemBack() throws {
        var random = SeededGenerator(state: 3)
        let result = rules.apply(to: Self.all, picked: 1)
        var queue = PlayQueue()
        queue.replace(with: result.entries, startingAt: result.picked, shuffled: true, using: &random)
        queue.putBack(try #require(result.leftOut))
        #expect(queue.current == a)
        #expect(Set(queue.entries.names) == Set(Self.all.names))
        queue.unshuffle()
        #expect(queue.entries.names == ["a", "intro", "mix", "a-inst", "b"])
        #expect(queue.current == a)
    }
}
