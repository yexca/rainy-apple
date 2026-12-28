import Foundation
import Testing
@testable import RainyPlayer

struct PlayerSettingsTests {
    @Test func settingsReadBackTheSame() throws {
        var settings = PlayerSettings()
        settings.quality = .kbps192
        settings.meteredQuality = .kbps128
        settings.transcodeFormat = .opus
        settings.replayGain = .album
        settings.preloadsNext = false
        settings.skipsLongTracks = false
        settings.longTrackMinutes = 25
        settings.skipsInstrumentals = false
        settings.episodeSpeed = 1.25
        settings.repeatMode = .all
        settings.isInfinite = true
        settings.volume = 0.4
        settings.isMuted = true
        settings.stopsWhenAway = true
        settings.awayMinutes = 90
        let stored = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(PlayerSettings.self, from: stored) == settings)
    }

    @Test func whatThisVersionDoesNotKnowLeavesTheDefault() throws {
        let stored = #"{"quality": "64", "replayGain": 3, "volume": 0.5, "awayMinutes": 0, "new": []}"#
        let settings = try JSONDecoder().decode(PlayerSettings.self, from: Data(stored.utf8))
        var expected = PlayerSettings()
        expected.volume = 0.5
        expected.awayMinutes = 1
        #expect(settings == expected)
    }

    @Test(arguments: [#"{"quality": "192"}"#, #"{"quality": "192", "meteredQuality": "64"}"#])
    func theQualityOfBeforeIsTheOneForEveryNetwork(stored: String) throws {
        let settings = try JSONDecoder().decode(PlayerSettings.self, from: Data(stored.utf8))
        #expect(settings.quality == .kbps192)
        #expect(settings.meteredQuality == .kbps192)
    }

    @Test func numbersStayInTheirRange() {
        var settings = PlayerSettings()
        settings.longTrackMinutes = 0
        #expect(settings.longTrackMinutes == 1)
        settings.longTrackMinutes = 100_000
        #expect(settings.longTrackMinutes == 600)
        settings.episodeSpeed = 0
        #expect(settings.episodeSpeed == 0.5)
        settings.episodeSpeed = 100
        #expect(settings.episodeSpeed == 3)
        settings.episodeSpeed = .infinity
        #expect(settings.episodeSpeed == 1)
        settings.volume = 1.2
        #expect(settings.volume == 1)
        settings.volume = .nan
        #expect(settings.volume == 1)
    }
}
