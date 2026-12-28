import MediaPlayer
import RainyPlayer

/// The part of the system that `SystemMediaControls` writes to. Tests replace it, because what is published here takes
/// the place of whatever the user is listening to.
@MainActor
protocol MediaCenter: AnyObject {
    var onCommand: (@MainActor (RemoteCommand) -> Void)? { get set }
    /// Nil when nothing plays.
    func publish(_ info: [String: Any]?, isPlaying: Bool)
    func offer(_ commands: OfferedCommands)
}

enum OfferedCommands { case none, live, song, episode }

@MainActor
final class SystemMediaCenter: MediaCenter {
    var onCommand: (@MainActor (RemoteCommand) -> Void)?

    private let center = MPRemoteCommandCenter.shared()
    private var targets: [(command: MPRemoteCommand, token: Any)] = []

    init() {
        let simple: [(MPRemoteCommand, RemoteCommand)] = [
            (center.playCommand, .play),
            (center.pauseCommand, .pause),
            (center.togglePlayPauseCommand, .togglePlayPause),
            (center.stopCommand, .stop),
            (center.nextTrackCommand, .next),
            (center.previousTrackCommand, .previous),
        ]
        for (command, meaning) in simple { listen(to: command) { _ in meaning } }
        listen(to: center.changePlaybackPositionCommand) { event in
            (event as? MPChangePlaybackPositionCommandEvent).map { .seek(to: $0.positionTime) }
        }
        center.skipBackwardCommand.preferredIntervals = [EpisodeSkip.back as NSNumber]
        center.skipForwardCommand.preferredIntervals = [EpisodeSkip.forward as NSNumber]
        listen(to: center.skipBackwardCommand) { event in
            (event as? MPSkipIntervalCommandEvent).map { .skip(by: -$0.interval) }
        }
        listen(to: center.skipForwardCommand) { event in
            (event as? MPSkipIntervalCommandEvent).map { .skip(by: $0.interval) }
        }
        offer(.none)
    }

    isolated deinit {
        for (command, token) in targets { command.removeTarget(token) }
    }

    func publish(_ info: [String: Any]?, isPlaying: Bool) {
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        // iOS looks at the audio session instead.
        center.playbackState = info == nil ? .stopped : isPlaying ? .playing : .paused
    }

    func offer(_ commands: OfferedCommands) {
        for (command, _) in targets { command.isEnabled = commands != .none }
        center.changePlaybackPositionCommand.isEnabled = commands == .song || commands == .episode
        // The system shows these in place of "next" and "previous", which headphones still send.
        for command in [center.skipBackwardCommand, center.skipForwardCommand] {
            command.isEnabled = commands == .episode
        }
    }

    private func listen(
        to command: MPRemoteCommand,
        _ meaning: @escaping @Sendable (MPRemoteCommandEvent) -> RemoteCommand?
    ) {
        // The framework calls this on any thread. Without `@Sendable` it would belong to the main actor, and crash.
        let token = command.addTarget { @Sendable [weak self] event in
            guard let command = meaning(event) else { return .commandFailed }
            Task { @MainActor in self?.onCommand?(command) }
            return .success
        }
        targets.append((command, token))
    }
}
