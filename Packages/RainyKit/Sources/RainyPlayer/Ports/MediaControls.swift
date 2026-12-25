import Foundation

/// The system's playback controls: lock screen, Control Center, headphone buttons and media keys. `RainyAudio`
/// implements it; tests use a fake.
@MainActor
public protocol MediaControls: AnyObject {
    var onCommand: (@MainActor (RemoteCommand) -> Void)? { get set }

    /// Shows what plays. Called when something changes, not for progress: the system runs the clock from `position` and
    /// `isPlaying`. `nil` clears the display and turns the commands off.
    func show(_ info: NowPlayingInfo?)
}

/// Times are relative to the entry: a song inside a longer file starts at 0.
public struct NowPlayingInfo: Sendable {
    public var entry: QueueEntry
    public var position: TimeInterval
    /// False while paused and while waiting for data.
    public var isPlaying: Bool

    public init(entry: QueueEntry, position: TimeInterval, isPlaying: Bool) {
        self.entry = entry
        self.position = position
        self.isPlaying = isPlaying
    }

    public var title: String { entry.title }
    public var artist: String { entry.artist }
    public var album: String { entry.album }
    /// Id for the cover endpoint; "" without a cover.
    public var coverArt: String { entry.coverArt }
    /// Nil for a live stream, which cannot be seeked.
    public var duration: TimeInterval? { entry.duration }
}

/// Equal is what looks the same: a star of the song, for one, is no news here.
extension NowPlayingInfo: Equatable {
    public static func == (one: Self, other: Self) -> Bool {
        one.position == other.position && one.isPlaying == other.isPlaying && one.duration == other.duration
            && one.title == other.title && one.artist == other.artist && one.album == other.album
            && one.coverArt == other.coverArt
    }
}

public enum RemoteCommand: Equatable, Sendable {
    case play, pause, togglePlayPause, stop, next, previous
    case seek(to: TimeInterval)
}
