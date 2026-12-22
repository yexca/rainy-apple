import AVFoundation
import RainyAPI
import RainyModel
import RainyPlayer
import Synchronization
import Testing
@testable import RainyAudio
@testable import RainyKit

/// Lets time pass until something is true.
@MainActor
func until(
    _ what: Comment? = nil,
    within limit: Duration = .seconds(30),
    _ condition: () -> Bool,
    sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    let deadline = ContinuousClock.now + limit
    while !condition() {
        try #require(ContinuousClock.now < deadline, what, sourceLocation: sourceLocation)
        try await Task.sleep(for: .milliseconds(5))
    }
}

extension QueuePlayerEngine {
    /// The app's engine without a sound.
    static func muted(_ client: APIClient) -> QueuePlayerEngine {
        QueuePlayerEngine(session: nil, makePlayer: {
            let player = AVQueuePlayer()
            player.isMuted = true
            return player
        }, locate: client.address(of:))
    }
}

/// Makes no sound and reports what a test tells it to.
@MainActor
final class StubEngine: AudioEngine {
    var onSignal: (@MainActor (LoadTicket, EngineSignal) -> Void)?
    var onSystemEvent: (@MainActor (SystemAudioEvent) -> Void)?

    private(set) var loads: [LoadRequest] = []
    private(set) var isLoaded = false

    func canPlay(_ track: Track) -> Bool { true }
    func load(_ request: LoadRequest) {
        loads.append(request)
        isLoaded = true
    }
    func preload(_ request: LoadRequest) {}
    func cancelPreload() {}
    func play() {}
    func pause() {}
    func stop() { isLoaded = false }
    func seek(to time: TimeInterval) {}
    func setGain(_ gain: Float, for ticket: LoadTicket, over duration: TimeInterval) {}
    func setVolume(_ volume: Float, over duration: TimeInterval) {}

    func report(_ signal: EngineSignal) {
        if let ticket = loads.last?.ticket { onSignal?(ticket, signal) }
    }
}

@MainActor
final class StubControls: MediaControls {
    var onCommand: (@MainActor (RemoteCommand) -> Void)?
    private(set) var shown: NowPlayingInfo?

    func show(_ info: NowPlayingInfo?) { shown = info }
}

final class MemoryCredentials: CredentialStore {
    private let state = Mutex<(credentials: [Credential], isLocked: Bool)>(([], false))

    var isLocked: Bool {
        get { state.withLock { $0.isLocked } }
        set { state.withLock { $0.isLocked = newValue } }
    }

    func credentials() throws(CredentialStoreError) -> [Credential] { state.withLock { $0.credentials } }

    func save(_ credential: Credential) throws(CredentialStoreError) {
        state.withLock { state in
            state.credentials.removeAll { $0.id == credential.id }
            state.credentials.append(credential)
        }
    }

    func remove(_ id: Credential.ID) throws(CredentialStoreError) {
        if isLocked { throw .locked }
        state.withLock { $0.credentials.removeAll { $0.id == id } }
    }
}
