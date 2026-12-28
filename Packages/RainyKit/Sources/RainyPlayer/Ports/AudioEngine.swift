import Foundation
import RainyModel

/// Makes the sound. `RainyAudio` implements it with AVFoundation; tests use a fake.
///
/// The engine plays one load, followed by at most one preloaded load, and reports what happens to them. It knows no
/// queue and decides nothing: whether to retry, skip or stop is up to the player.
///
/// Every time in this file is a *file time*: seconds from the start of the track's file, also when the stream is a
/// transcode that starts later or the entry is a song inside the file.
@MainActor
public protocol AudioEngine: AnyObject {
    /// Receives every signal. The engine never calls it while one of the methods below is running, and does not deliver
    /// what a later seek or pause has overtaken.
    var onSignal: (@MainActor (LoadTicket, EngineSignal) -> Void)? { get set }
    /// Receives what the system does to the audio. The same rule applies.
    var onSystemEvent: (@MainActor (SystemAudioEvent) -> Void)? { get set }

    /// Whether this device decodes the track's own file.
    func canPlay(_ track: Track) -> Bool

    /// Replaces everything that is loaded, and plays as soon as there is enough data.
    func load(_ request: LoadRequest)
    /// Buffers what comes after the current load, replacing an earlier preload. When the current load ends it plays by
    /// itself: the engine reports `ended` for the one, then `playing` for the other. When it has just ended, and only
    /// the signal is still on its way, the preload plays at once.
    func preload(_ request: LoadRequest)
    /// Forgets the preload. The current load then ends in silence.
    func cancelPreload()

    func play()
    func pause()
    /// Unloads everything.
    func stop()
    /// Moves within the current load. Playback goes on if it was running and stays paused if it was not.
    func seek(to time: TimeInterval)

    /// Moves the gain of a load, the current or the preloaded one, to a new value.
    func setGain(_ gain: Float, for ticket: LoadTicket, over duration: TimeInterval)
    /// Changes how fast the current load plays. It does not start one that is paused.
    func setRate(_ rate: Double, for ticket: LoadTicket)
    /// Moves the volume of everything the engine plays to a new value, 0...1.
    func setVolume(_ volume: Float, over duration: TimeInterval)
}

/// Identifies one load. Signals carry it, so one that arrives late, after the player moved on, is recognized.
public struct LoadTicket: Hashable, Sendable {
    public let number: Int

    public init(number: Int) { self.number = number }
}

public struct LoadRequest: Equatable, Sendable {
    public var ticket: LoadTicket
    public var source: PlaybackSource
    public var start: TimeInterval
    /// Where to stop when that is before the end of the file: the end of a song inside it.
    public var end: TimeInterval?
    /// Length of the whole file as the server knows it, 0 when unknown. A transcode carries no length of its own, so
    /// this is how the engine tells a finished one from one that was cut off.
    public var fileDuration: TimeInterval
    /// Linear, 0...1. Applies to this load only, on top of the engine's volume.
    public var gain: Float
    /// How fast it plays, 1 as it is. The pitch stays the same.
    public var rate: Double

    public init(
        ticket: LoadTicket,
        source: PlaybackSource,
        start: TimeInterval = 0,
        end: TimeInterval? = nil,
        fileDuration: TimeInterval = 0,
        gain: Float = 1,
        rate: Double = 1
    ) {
        self.ticket = ticket
        self.source = source
        self.start = start
        self.end = end
        self.fileDuration = fileDuration
        self.gain = gain
        self.rate = rate
    }
}

public enum PlaybackSource: Equatable, Sendable {
    /// A downloaded original.
    case file(URL)
    /// The track's own file from the server, which answers byte ranges.
    case original(Track.ID)
    /// A live transcode that starts at a file time. It has no byte ranges and no length; another position needs another
    /// request.
    case transcode(Track.ID, Transcode, from: TimeInterval)
    /// A station's own stream: no length, no seeking.
    case radio(URL)
}

public struct Transcode: Hashable, Sendable {
    public var format: StreamFormat
    /// kbit/s.
    public var bitrate: Int

    public init(format: StreamFormat, bitrate: Int) {
        self.format = format
        self.bitrate = bitrate
    }
}

public enum EngineSignal: Equatable, Sendable {
    /// Sound is running from this position: after a load, a stall, a pause or a seek, and when a preload takes over.
    case playing(at: TimeInterval)
    /// Playback ran out of data and waits for more.
    case stalled(at: TimeInterval)
    /// Data arrived while the load waits, before its first sound or during a stall. A slow connection sends these; a
    /// dead one does not. At most about one a second.
    case received
    /// Playback stopped although nobody called `pause()`. It is reported up to a second late, and the system event that
    /// explains it may follow within another.
    case paused(at: TimeInterval)
    /// The load played to its end.
    case ended(at: TimeInterval)
    /// The load cannot go on, and the engine has unloaded it, together with a preload. A failed preload leaves the
    /// current load alone.
    case failed(EngineFailure, at: TimeInterval)
}

public enum EngineFailure: Equatable, Sendable {
    /// The session is over (401).
    case unauthorized
    /// The user may not have this file (403).
    case forbidden
    /// The file is gone (404).
    case missing
    /// The server transcodes as much as it can (503).
    case busy
    /// No answer, or the stream broke off.
    case unreachable
    /// The data arrived but cannot be decoded.
    case undecodable
}

public enum SystemAudioEvent: Equatable, Sendable {
    /// Something else took the audio, such as a call. Playback is paused.
    case interruptionBegan
    /// `shouldResume` is the system's hint that playback may go on.
    case interruptionEnded(shouldResume: Bool)
    /// The output went away, such as unplugged headphones: playback must not go on through the speaker.
    case outputLost
}
