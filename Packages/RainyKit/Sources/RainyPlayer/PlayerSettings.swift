import Foundation
import RainyModel

/// What the listener chose and the app keeps for the next start. The app stores it whenever `PlayerStore.settings`
/// changes. Shuffle belongs to the queue and is stored with it.
public struct PlayerSettings: Equatable, Sendable {
    public var quality = StreamQuality.original
    /// In place of `quality` where data may cost: over cellular, a personal hotspot, or in Low Data Mode.
    public var meteredQuality = StreamQuality.original
    /// Used whenever the server transcodes.
    public var transcodeFormat = StreamFormat.mp3
    public var replayGain = ReplayGainMode.off
    /// Buffers the next song before the current one ends.
    public var preloadsNext = true

    public var skipsLongTracks = true
    public var longTrackMinutes = 10 {
        didSet { longTrackMinutes = longTrackMinutes.clamped(to: 1...600) }
    }
    public var skipsInstrumentals = true

    /// How fast episodes of programs play; music never changes. The same for all of them.
    public var episodeSpeed = 1.0 {
        didSet { episodeSpeed = episodeSpeed.isFinite ? episodeSpeed.clamped(to: 0.5...3) : 1 }
    }
    /// What there is to choose from.
    public static let episodeSpeeds = [0.75, 1, 1.25, 1.5, 1.75, 2]

    public var repeatMode = RepeatMode.off
    public var isInfinite = false

    /// Where the slider is, 0...1.
    public var volume = 1.0 {
        didSet { volume = volume.isFinite ? volume.clamped(to: 0...1) : 1 }
    }
    public var isMuted = false

    /// Stops playback when the listener is away.
    public var stopsWhenAway = false
    public var awayMinutes = 30 {
        didSet { awayMinutes = awayMinutes.clamped(to: 1...1440) }
    }

    public init() {}
}

public enum StreamQuality: String, Codable, CaseIterable, Sendable {
    case original
    case kbps320 = "320", kbps192 = "192", kbps128 = "128"

    /// kbit/s; nil for no limit.
    public var bitrateLimit: Int? { Int(rawValue) }
}

public enum ReplayGainMode: String, Codable, CaseIterable, Sendable { case off, track, album }

public enum RepeatMode: String, Codable, CaseIterable, Sendable { case off, all, one }

// Another version of the app may have written them: a value it does not know leaves the default.
extension PlayerSettings: Codable {
    private enum CodingKeys: CodingKey {
        case quality, meteredQuality, transcodeFormat, replayGain, preloadsNext
        case skipsLongTracks, longTrackMinutes, skipsInstrumentals, episodeSpeed
        case repeatMode, isInfinite, volume, isMuted, stopsWhenAway, awayMinutes
    }

    public init(from decoder: any Decoder) throws {
        // Not `self`: an initializer sets it without the limits above.
        var settings = PlayerSettings()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, into value: inout Value) {
            if let stored = try? values.decode(Value.self, forKey: key) { value = stored }
        }
        read(.quality, into: &settings.quality)
        // There was one for every network before.
        settings.meteredQuality = settings.quality
        read(.meteredQuality, into: &settings.meteredQuality)
        read(.transcodeFormat, into: &settings.transcodeFormat)
        read(.replayGain, into: &settings.replayGain)
        read(.preloadsNext, into: &settings.preloadsNext)
        read(.skipsLongTracks, into: &settings.skipsLongTracks)
        read(.longTrackMinutes, into: &settings.longTrackMinutes)
        read(.skipsInstrumentals, into: &settings.skipsInstrumentals)
        read(.episodeSpeed, into: &settings.episodeSpeed)
        read(.repeatMode, into: &settings.repeatMode)
        read(.isInfinite, into: &settings.isInfinite)
        read(.volume, into: &settings.volume)
        read(.isMuted, into: &settings.isMuted)
        read(.stopsWhenAway, into: &settings.stopsWhenAway)
        read(.awayMinutes, into: &settings.awayMinutes)
        self = settings
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
