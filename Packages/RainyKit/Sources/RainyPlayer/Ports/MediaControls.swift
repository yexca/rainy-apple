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
public struct NowPlayingInfo: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    /// Id for the cover endpoint; "" without a cover.
    public var coverArt: String
    /// Nil for a live stream, which cannot be seeked.
    public var duration: TimeInterval?
    public var position: TimeInterval
    /// False while paused and while waiting for data.
    public var isPlaying: Bool

    public init(
        title: String,
        artist: String,
        album: String,
        coverArt: String,
        duration: TimeInterval?,
        position: TimeInterval,
        isPlaying: Bool
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.coverArt = coverArt
        self.duration = duration
        self.position = position
        self.isPlaying = isPlaying
    }
}

public enum RemoteCommand: Equatable, Sendable {
    case play, pause, togglePlayPause, stop, next, previous
    case seek(to: TimeInterval)
}
