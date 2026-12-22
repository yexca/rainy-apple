import RainyModel
import Testing
@testable import RainyPlayer

struct ReplayGainTests {
    private let measured = Loudness(gain: -20, peak: 1)

    private func gain(
        track trackGain: Double? = nil, album: Double? = nil, trackPeak: Double? = nil, albumPeak: Double? = nil,
        mode: ReplayGainMode = .track, measured: Loudness? = nil
    ) -> Float {
        let track = track("a") {
            $0.rgTrackGain = trackGain
            $0.rgAlbumGain = album
            $0.rgTrackPeak = trackPeak
            $0.rgAlbumPeak = albumPeak
        }
        return ReplayGain.gain(for: track, mode: mode, measured: measured)
    }

    @Test func aTrackWithoutTagsUsesWhatTheServerMeasured() {
        #expect(gain(mode: .track, measured: measured) == 0.1)
        #expect(gain(mode: .album, measured: measured) == 0.1)
        #expect(gain(mode: .off, measured: measured) == 1)
        #expect(gain(mode: .track) == 1)
    }

    @Test func tagsComeFirstAndStandInForEachOther() {
        #expect(gain(track: -40, measured: measured) == 0.01)
        #expect(gain(album: -40, measured: measured) == 0.01)
        #expect(gain(track: -40, mode: .album) == 0.01)
        #expect(gain(track: -20, album: -40, mode: .album) == 0.01)
        #expect(gain(track: -20, album: -40, mode: .track) == 0.1)
    }

    @Test func thePeakStaysBelowFullScaleAndNothingGetsLouder() {
        #expect(gain(measured: Loudness(gain: 0, peak: 2)) == 0.5)
        #expect(gain(measured: Loudness(gain: 6, peak: 0.1)) == 1)
        #expect(gain(track: 0, trackPeak: 4) == 0.25)
        #expect(gain(track: 6, trackPeak: 0) == 1)
    }
}

struct LoudnessLookupTests {
    private var lookup = LoudnessLookup()
    private let loudness = Loudness(gain: -8, peak: 1)

    @Test mutating func theCurrentTrackIsMeasuredFirstAndThenTheNext() {
        #expect(want("a", "b") == [.measure("a")])
        #expect(want("a", "b") == [])
        lookup.finish("a", with: .success(loudness), now: 0)
        #expect(lookup.known["a"] == loudness)
        #expect(want("a", "b") == [.measure("b")])
        lookup.finish("b", with: .success(loudness), now: 0)
        #expect(want("b", "a") == [])
    }

    @Test mutating func aRequestIsKeptWhenItsTrackIsNextAndStoppedWhenItIsSkipped() {
        #expect(want("a", "b") == [.measure("a")])
        #expect(want("b", "a") == [])
        #expect(want("c", "d") == [.cancel, .measure("c")])
        #expect(want() == [.cancel])
    }

    @Test mutating func aFailureIsRepeatedOnceAnotherTrackComesFirst() {
        _ = want("a")
        lookup.finish("a", with: .failure(.failed), now: 0)
        #expect(want("a") == [])
        #expect(pause("a") == [])
        #expect(want("a") == [], "Pausing is no reason to ask again")
        #expect(want("b", "a") == [.measure("b")])
        lookup.finish("b", with: .success(loudness), now: 0)
        #expect(want("b", "a") == [.measure("a")])
    }

    @Test mutating func whilePausedNothingStarts() {
        #expect(pause("a") == [])
        #expect(want("a", "b") == [.measure("a")])
        #expect(pause("a", "c") == [])
        #expect(pause("c") == [.cancel])
    }

    @Test mutating func aBusyServerIsAskedAgainAfterTheTimeItGives() {
        _ = want("a", "b")
        lookup.finish("a", with: .failure(.busy(retryAfter: 5)), now: 100)
        #expect(want("a", "b", now: 104.9) == [])
        #expect(want("c", "d", now: 105) == [.measure("c")], "It asks for what matters by then")
    }

    @Test(arguments: [(0.0, 1.0), (30, 30), (600, 60)])
    mutating func theTimeABusyServerGivesHasLimits(given: Double, waited: Double) {
        _ = want("a")
        lookup.finish("a", with: .failure(.busy(retryAfter: given)), now: 100)
        #expect(lookup.busyUntil == 100 + waited)
    }

    @Test mutating func pausingEndsTheWaitForABusyServer() {
        _ = want("a")
        lookup.finish("a", with: .failure(.busy(retryAfter: 5)), now: 100)
        #expect(pause("a", now: 101) == [])
        #expect(want("a", now: 102) == [.measure("a")])
    }

    private mutating func want(_ tracks: Track.ID..., now: Double = 0) -> [LoudnessLookup.Step] {
        lookup.update(wanted: tracks, isPlaying: true, now: now)
    }

    private mutating func pause(_ tracks: Track.ID..., now: Double = 0) -> [LoudnessLookup.Step] {
        lookup.update(wanted: tracks, isPlaying: false, now: now)
    }
}
