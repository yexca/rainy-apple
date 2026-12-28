import Foundation
@testable import RainyModel
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyScreens

@Suite(.ownDirectory)
@MainActor
struct ShareModelTests {
    private let rainy: FakeRainy
    private let account: Account
    private var entry: QueueEntry {
        var track = FakeRainy.tracks[0]
        track.artist = "Someone"
        return QueueEntry(track)
    }

    init() async throws {
        rainy = try await FakeRainy()
        account = try await .signedIn(to: rainy)
    }

    private func answer(_ lines: [Lyrics.Line]) throws {
        let answer = String(decoding: try JSONEncoder().encode(Lyrics(synced: true, lines: lines)), as: UTF8.self)
        rainy.change { $0.answers["/api/lyrics/t1"] = answer }
    }

    /// Lines a second apart; an empty one is a pause.
    private func model(_ lines: [String], from line: LyricSheet.Line.ID? = nil) async throws -> ShareModel {
        try answer(lines.enumerated().map { Lyrics.Line(start: Int64($0) * 1000, text: $1) })
        let model = ShareModel(SongToShare(entry, line: line))
        await model.loadLyrics(from: account)
        return model
    }

    @Test func aSongIsItsTitleAndArtist() {
        let model = ShareModel(SongToShare(entry))
        #expect(model.subject == .cover)
        #expect(model.card == ShareCard(title: "Song 1", artist: "Someone", lines: []))
    }

    @Test func aSongInsideAFileHasItsOwnTitle() {
        let segment = TrackSegment(position: 1, startMs: 0, endMs: 1000, title: "Inside", artist: "Somebody")
        let model = ShareModel(SongToShare(QueueEntry(segment, of: FakeRainy.tracks[0])))
        #expect(model.card?.title == "Inside")
        #expect(model.card?.artist == "Somebody")
    }

    @Test func theLinesStayInTheirOrder() async throws {
        let model = try await model(["one", "two", "", "three"], from: 3)
        #expect(model.subject == .lyrics)
        #expect(model.lines.map(\.text) == ["one", "two", "three"])
        model.toggle(model.lines[0])
        #expect(model.card?.lines.map(\.text) == ["one", "three"])
        model.toggle(model.lines[2])
        #expect(model.card?.lines.map(\.text) == ["one"])
    }

    @Test func aPictureOfLyricsHasALine() async throws {
        let model = try await model(["", "one", "two"], from: 0)
        #expect(model.card?.lines.map(\.text) == ["one"], "A pause was chosen")
        model.toggle(model.lines[0])
        #expect(model.card?.lines.map(\.text) == ["one"])

        let other = try await self.model(["one", "two"])
        #expect(other.card?.lines == [])
        other.subject = .lyrics
        #expect(other.card?.lines.map(\.text) == ["one"])
    }

    @Test func thereIsRoomForSomeLinesOnly() async throws {
        let model = try await model((1...8).map(String.init), from: 0)
        model.lines.forEach(model.toggle)
        // The first one was chosen already, and goes when another is there.
        #expect(model.chosen.count == ShareModel.maxLines)
        let left = model.lines.filter { !model.chosen.contains($0.id) }
        #expect(!left.isEmpty)
        #expect(left.allSatisfy { !model.canChoose($0) })
        #expect(model.lines.filter { model.chosen.contains($0.id) }.allSatisfy(model.canChoose))
    }

    @Test func translationsAreUpToTheListener() async throws {
        try answer([Lyrics.Line(start: 1000, text: "夜に"), Lyrics.Line(start: 1000, text: "At night")])
        let model = ShareModel(SongToShare(entry, line: 0))
        await model.loadLyrics(from: account)
        #expect(model.hasTranslations)
        #expect(model.card?.lines == [ShareCard.Line(text: "夜に", translations: ["At night"])])
        model.showsTranslations = false
        #expect(model.card?.lines == [ShareCard.Line(text: "夜に", translations: [])])
    }

    @Test func withoutLyricsThereIsStillTheSong() async {
        let model = ShareModel(SongToShare(entry, line: 2))
        #expect(model.card == nil)
        await model.loadLyrics(from: account)
        #expect(model.subject == .cover)
        #expect(model.lines.isEmpty)
        #expect(model.card?.title == "Song 1")
    }
}
