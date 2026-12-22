import AVFoundation

/// The system's audio session as far as the engine needs it. macOS has none.
protocol AudioSession: Sendable {
    /// Takes the audio output. Fails while something more important holds it, such as a call.
    func activate() async throws
    var events: AsyncStream<AudioSessionEvent> { get }
}

enum AudioSessionEvent: Equatable, Sendable {
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool)
    case outputLost
    /// Every player object is dead.
    case servicesReset
}

#if !os(macOS)
struct SystemAudioSession: AudioSession {
    /// Runs off the main actor because the system takes its time. The category is set each time: a reset of the media
    /// services forgets it.
    @concurrent
    func activate() async throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        try session.setActive(true)
    }

    var events: AsyncStream<AudioSessionEvent> {
        let (events, continuation) = AsyncStream<AudioSessionEvent>.makeStream()
        let names = [
            AVAudioSession.interruptionNotification,
            AVAudioSession.routeChangeNotification,
            AVAudioSession.mediaServicesWereResetNotification,
        ]
        let watching = names.map { name in
            Task {
                let notes = NotificationCenter.default.notifications(named: name)
                for await event in notes.compactMap({ AudioSessionEvent($0) }) { continuation.yield(event) }
            }
        }
        continuation.onTermination = { _ in
            for task in watching { task.cancel() }
        }
        return events
    }
}

extension AudioSessionEvent {
    init?(_ note: Notification) {
        func value<Value: RawRepresentable>(_ key: String) -> Value? where Value.RawValue == UInt {
            (note.userInfo?[key] as? UInt).flatMap(Value.init)
        }
        switch note.name {
        case AVAudioSession.interruptionNotification:
            let type: AVAudioSession.InterruptionType? = value(AVAudioSessionInterruptionTypeKey)
            let reason: AVAudioSession.InterruptionReason? = value(AVAudioSessionInterruptionReasonKey)
            let options = AVAudioSession.InterruptionOptions(
                rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            )
            switch type {
            // Headphones that disconnect can arrive as an interruption, and must not resume when it ends.
            case .began: self = reason == .routeDisconnected ? .outputLost : .interruptionBegan
            case .ended: self = .interruptionEnded(shouldResume: options.contains(.shouldResume))
            default: return nil
            }
        case AVAudioSession.routeChangeNotification:
            let reason: AVAudioSession.RouteChangeReason? = value(AVAudioSessionRouteChangeReasonKey)
            guard reason == .oldDeviceUnavailable else { return nil }
            self = .outputLost
        case AVAudioSession.mediaServicesWereResetNotification:
            self = .servicesReset
        default:
            return nil
        }
    }
}
#endif
