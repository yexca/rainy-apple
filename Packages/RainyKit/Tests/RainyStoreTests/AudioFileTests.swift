import Foundation
import Testing
@testable import KitSupport
@testable import RainyStore

/// The system plays a file only when its name fits its content.
@Suite(.ownDirectory)
struct AudioFileTests {
    private func suffix(of bytes: [UInt8]) throws -> String? {
        try FileManager.default.createDirectory(at: TestDirectory.url, withIntermediateDirectories: true)
        let file = TestDirectory.url.appending(path: "song.part")
        try Data(bytes).write(to: file)
        return AudioFile.suffix(of: file)
    }

    private func text(_ text: String) -> [UInt8] { Array(text.utf8) }

    @Test func theContentSaysWhatItIs() throws {
        let page = text("OggS") + Array(repeating: 0, count: 22) + [1, 19]
        let known: [(String, [UInt8])] = [
            ("flac", text("fLaC") + [0, 0, 0, 34]),
            ("wav", text("RIFF") + [0, 0, 0, 0] + text("WAVE")),
            ("aiff", text("FORM") + [0, 0, 0, 0] + text("AIFF")),
            ("aiff", text("FORM") + [0, 0, 0, 0] + text("AIFC")),
            ("m4a", [0, 0, 0, 32] + text("ftypM4A ")),
            ("opus", page + text("OpusHead")),
            ("ogg", page + [1] + text("vorbis")),
            ("mp3", [0xFF, 0xFB, 0x90, 0x00]),
            ("mp3", [0xFF, 0xF3, 0x90, 0x00]),
            ("mp3", [0xFF, 0xE3, 0x90, 0x00]),
            ("aac", [0xFF, 0xF1, 0x50, 0x80]),
        ]
        for (name, bytes) in known { #expect(try suffix(of: bytes) == name) }
    }

    @Test func tagsInFrontDoNotHideIt() throws {
        // 300 bytes of tags: 2 * 128 + 44.
        let tags = text("ID3") + [4, 0, 0, 0, 0, 2, 44] + Array(repeating: 1, count: 300)
        #expect(try suffix(of: tags + text("fLaC")) == "flac")
        #expect(try suffix(of: tags + Array(repeating: 0, count: 1000) + [0xFF, 0xF1, 0x50, 0x80]) == "aac")
        #expect(try suffix(of: tags + [0xFF, 0xFB, 0x90, 0x00]) == "mp3")
        #expect(try suffix(of: tags) == "mp3")
    }

    @Test func anythingElseIsNoMusic() throws {
        let others: [[UInt8]] = [
            [], [0xFF], text("<!DOCTYPE html>"), text(#"{"error":{}}"#), text("RIFF    AVI LIST"),
            text("OggS") + Array(repeating: 0, count: 22) + [1, 19] + text("theora"), [0xFF, 0xFE, 0x3C, 0x00],
        ]
        for bytes in others { #expect(try suffix(of: bytes) == nil) }
        #expect(AudioFile.suffix(of: TestDirectory.url.appending(path: "nothing.part")) == nil)
    }
}
