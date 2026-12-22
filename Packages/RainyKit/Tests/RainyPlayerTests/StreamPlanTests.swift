import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

struct StreamPlanTests {
    private let file = URL(filePath: "/downloads/a.mp3")
    private let flac = track("a") {
        $0.suffix = "flac"
        $0.codec = "flac"
        $0.bitrate = 900
    }

    private func source(
        _ track: Track, _ quality: StreamQuality = .original, localFile: URL? = nil, isPlayable: Bool = true
    ) -> PlaybackSource {
        StreamPlan(quality: quality, format: .aac, localFile: localFile, isPlayable: isPlayable)
            .source(for: track, from: 30)
    }

    private func transcode(_ bitrate: Int) -> PlaybackSource {
        .transcode("a", Transcode(format: .aac, bitrate: bitrate), from: 30)
    }

    @Test func theOriginalIsPlayedWhenItCanBe() {
        #expect(source(flac) == .original("a"))
        #expect(source(flac, isPlayable: false) == transcode(320))
    }

    @Test func aDownloadComesFirstAtAnyQuality() {
        #expect(source(flac, .kbps128, localFile: file) == .file(file))
        #expect(source(flac, .kbps128, localFile: file, isPlayable: false) == transcode(128))
    }

    @Test(arguments: [
        (128, StreamQuality.kbps192, false), (192, .kbps192, false), (256, .kbps192, true), (0, .kbps320, true),
    ])
    func aLimitTranscodesWhatIsAboveItOrUnknown(bitrate: Int, quality: StreamQuality, transcodes: Bool) {
        #expect(source(track("a") { $0.bitrate = bitrate }, quality).isTranscode == transcodes)
    }

    @Test func aLimitTranscodesLosslessFilesOfAnyBitRate() {
        var quiet = flac
        quiet.bitrate = 100
        #expect(source(quiet, .kbps320) == transcode(320))
    }

    @Test(arguments: [
        ("FLAC", "", 0, true), ("m4a", "alac", 16, true), ("m4a", "aac", 16, false), ("wv", "", 0, true),
        ("mp3", "mp3", 0, false), ("mka", "unknown", 24, true), ("mka", "unknown", 0, false),
    ])
    func losslessFilesAreRecognized(suffix: String, codec: String, bitDepth: Int, isLossless: Bool) {
        let track = track("a") {
            $0.suffix = suffix
            $0.codec = codec
            $0.bitDepth = bitDepth
        }
        #expect(track.isLossless == isLossless)
    }
}
