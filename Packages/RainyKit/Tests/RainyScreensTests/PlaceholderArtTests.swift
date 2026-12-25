import Foundation
import Testing
@testable import RainyModel
@testable import RainyPlayer
@testable import RainyScreens

struct PlaceholderArtTests {
    /// The numbers come from the web app's own code (`placeholder-art.ts`, v0.4.5). With others, an album without a
    /// cover would look different here and there.
    @Test(arguments: [
        ("", 0), ("Rain", 1), ("Rainy Season", 1), ("Puddles", 2), ("雨の日", 0), ("雨天", 2), ("にわか雨", 2),
        // More than one code point for what looks like one character, and more than 16 bits in one.
        ("☔️", 0), ("🌧️ Drizzle", 0), ("👩‍👩‍👧", 1), ("Caf\u{e9}", 1), ("Cafe\u{301}", 2),
        // Longer than 32 bits hold.
        ("The Quick Brown Fox Jumps Over the Lazy Dog 1234567890", 2),
    ])
    func aTitleHasTheCoverOfTheWebApp(title: String, number: Int) {
        #expect(PlaceholderArt.cover(for: title) == .cover(number))
    }

    @Test func aSongHasThePictureOfItsAlbum() {
        var album = Album(id: "a")
        album.name = "Puddles"
        var song = Track(id: "t")
        (song.title, song.album) = ("Rain", "Puddles")
        #expect(song.placeholder == .cover(2))
        #expect(song.placeholder == album.placeholder)
        #expect(QueueEntry(song).placeholder == song.placeholder)
        // The file keeps its picture, whatever plays of it.
        let segment = TrackSegment(position: 1, startMs: 0, endMs: 9, title: "雨の日")
        #expect(QueueEntry(segment, of: song).placeholder == song.placeholder)
        var play = Play()
        (play.title, play.album) = ("Rain", "Puddles")
        #expect(play.placeholder == song.placeholder)
        #expect(ListeningReport.TopEntry(name: "Rain", track: song).placeholder == song.placeholder)
    }

    @Test func aSongWithoutAnAlbumGoesByItsTitle() {
        var song = Track(id: "t")
        song.title = "Rain"
        #expect(song.placeholder == .cover(1))
        #expect(Play(title: "Rain").placeholder == .cover(1))
        #expect(ListeningReport.TopEntry(name: "Rain").placeholder == .cover(1))
    }

    @Test func aStationHasItsOwn() {
        #expect(QueueEntry(RadioStation(id: "r", name: "Rain", streamUrl: "")).placeholder == .station)
    }
}
