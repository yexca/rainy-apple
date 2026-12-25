import MediaPlayer
import RainyPlayer
@testable import RainyAudio

/// Stands in for the system, so that the user's own playback stays on their lock screen.
@MainActor
final class FakeCenter: MediaCenter {
    var onCommand: (@MainActor (RemoteCommand) -> Void)?
    private(set) var published: [[String: Any]?] = []
    private(set) var isPlaying = false
    private(set) var offered: OfferedCommands?

    var last: [String: Any] { published.last.flatMap { $0 } ?? [:] }
    var artwork: MPMediaItemArtwork? { last[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork }
    var elapsed: Double? { last[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double }

    func publish(_ info: [String: Any]?, isPlaying: Bool) {
        published.append(info)
        self.isPlaying = isPlaying
    }

    func offer(_ commands: OfferedCommands) { offered = commands }
}
