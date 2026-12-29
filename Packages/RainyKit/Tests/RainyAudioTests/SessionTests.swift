import AVFoundation
import LoopbackServer
import RainyPlayer
import Synchronization
import Testing
@testable import RainyAudio

/// An audio session that does what a test says.
private final class FakeSession: AudioSession {
    let events: AsyncStream<AudioSessionEvent>
    private let continuation: AsyncStream<AudioSessionEvent>.Continuation
    private let state = Mutex((activations: 0, isBusy: false))

    init() { (events, continuation) = AsyncStream.makeStream() }

    var activations: Int { state.withLock { $0.activations } }
    /// While a call holds the output.
    var isBusy: Bool {
        get { state.withLock { $0.isBusy } }
        set { state.withLock { $0.isBusy = newValue } }
    }

    func send(_ event: AudioSessionEvent) { continuation.yield(event) }

    func activate() async throws {
        let isBusy = state.withLock { state in
            state.activations += 1
            return state.isBusy
        }
        if isBusy { throw CancellationError() }
    }
}

@Suite(.uncrowded)
@MainActor
struct SessionTests {
    private let session = FakeSession()

    private func playingRig() async throws -> Rig {
        let rig = Rig(try await Music(seconds: 20).server(), session: session)
        rig.load(.original())
        try await rig.next(.playing)
        return rig
    }

    @Test func `the session is activated when playback starts, and once`() async throws {
        let rig = Rig(try await Music(seconds: 20).server(), session: session)
        try await Task.sleep(for: .milliseconds(100))
        #expect(session.activations == 0)
        rig.load(.original())
        try await rig.next(.playing)
        rig.call { $0.pause() }
        rig.call { $0.play() }
        try await rig.next(.playing, after: rig.log.count)
        #expect(session.activations == 1)
    }

    @Test func `playback that may not start is reported as paused`() async throws {
        session.isBusy = true
        let rig = Rig(try await Music(seconds: 20).server(), session: session)
        rig.load(.original(from: 5))
        #expect(try await rig.next(.paused).signal == .paused(at: 5))
        session.isBusy = false
        rig.call { $0.play() }
        try await rig.expect(.playing, from: 5)
    }

    @Test func `an interruption is reported as one, and playing takes the output back`() async throws {
        let rig = try await playingRig()
        // The system pauses the player, and says why a little later.
        rig.player.pause()
        try await Task.sleep(for: .milliseconds(50))
        session.send(.interruptionBegan)
        session.send(.interruptionEnded(shouldResume: true))
        try await rig.wait(for: "both events") { rig.events.count == 2 }
        #expect(rig.events == [.interruptionBegan, .interruptionEnded(shouldResume: true)])
        try await Task.sleep(for: .seconds(1.2))
        #expect(rig.states.count == 1)
        #expect(rig.player.rate == 0)

        let before = rig.log.count
        rig.call { $0.play() }
        try await rig.next(.playing, after: before)
        #expect(session.activations == 2)
    }

    @Test func `playback stops when the output goes away`() async throws {
        let rig = try await playingRig()
        session.send(.outputLost)
        try await rig.wait(for: "the event") { rig.events == [.outputLost] }
        #expect(rig.player.rate == 0)
    }

    @Test func `after a reset of the media services playback goes on with a new player`() async throws {
        let rig = try await playingRig()
        rig.call { $0.setVolume(0.5, over: 0) }
        var before = rig.log.count
        rig.call { $0.seek(to: 18) }
        try await rig.expect(.playing, after: before, from: 18)
        rig.preload(.original(2, "b", from: 19))
        before = rig.log.count
        session.send(.servicesReset)
        let stalled = try await rig.expect(.stalled, after: before, from: 18)
        let position = try #require(stalled.signal.position)
        try await rig.expect(.playing, after: before, from: position, since: stalled.time)
        #expect(rig.playersMade == 2)
        #expect(rig.player.volume == 0.5)
        #expect(session.activations == 2)
        try await rig.next(.ended, of: 1)
        try await rig.expect(.playing, of: 2, from: 19, following: 2)
    }

    @Test func `a paused load survives a reset of the media services`() async throws {
        let rig = try await playingRig()
        rig.call { $0.pause() }
        rig.call { $0.seek(to: 12) }
        try await Task.sleep(for: .milliseconds(300))
        session.send(.servicesReset)
        try await rig.wait(for: "the new player") { rig.playersMade == 2 }
        try await Task.sleep(for: .milliseconds(300))
        #expect(rig.states.count == 1)
        let before = rig.log.count
        rig.call { $0.play() }
        try await rig.expect(.playing, after: before, from: 12)
    }

    #if !os(macOS)
    @Test func `the system's session is one for long audio`() async throws {
        try await SystemAudioSession().activate()
        #expect(AVAudioSession.sharedInstance().category == .playback)
        #expect(AVAudioSession.sharedInstance().routeSharingPolicy == .longFormAudio)
    }

    @Test func `the system's notes are understood`() {
        func interruption(_ info: [String: UInt]) -> AudioSessionEvent? {
            AudioSessionEvent(Notification(name: AVAudioSession.interruptionNotification, userInfo: info))
        }
        func route(_ reason: AVAudioSession.RouteChangeReason) -> AudioSessionEvent? {
            AudioSessionEvent(Notification(
                name: AVAudioSession.routeChangeNotification,
                userInfo: [AVAudioSessionRouteChangeReasonKey: reason.rawValue]
            ))
        }
        let type = AVAudioSessionInterruptionTypeKey, reason = AVAudioSessionInterruptionReasonKey
        #expect(interruption([type: 1]) == .interruptionBegan)
        #expect(interruption([type: 1, reason: 4]) == .outputLost)
        #expect(interruption([type: 0]) == .interruptionEnded(shouldResume: false))
        let resuming = interruption([type: 0, AVAudioSessionInterruptionOptionKey: 1])
        #expect(resuming == .interruptionEnded(shouldResume: true))
        #expect(interruption([:]) == nil)
        #expect(route(.oldDeviceUnavailable) == .outputLost)
        #expect(route(.newDeviceAvailable) == nil)
        let reset = Notification(name: AVAudioSession.mediaServicesWereResetNotification)
        #expect(AudioSessionEvent(reset) == .servicesReset)
    }

    @Test func `the system's events arrive`() async throws {
        let listening = Task { () -> AudioSessionEvent? in
            for await event in SystemAudioSession().events where event == .servicesReset { return event }
            return nil
        }
        // The observer is in place a moment after the task starts.
        let posting = Task {
            while !Task.isCancelled {
                NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        #expect(await listening.value == .servicesReset)
        posting.cancel()
    }
    #endif
}
