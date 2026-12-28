import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

/// A `PlayerState` with a clock that only moves when a test says so.
@MainActor
final class Player {
    private(set) var state: PlayerState
    private(set) var now = Moment(uptime: 1000, date: Date(timeIntervalSince1970: 1_700_000_000))
    /// Everything since the start.
    private(set) var effects: [PlayerEffect] = []

    /// Songs play as they are: no preload and no skip rules, unless a test asks for them.
    init(
        canPlay: @escaping @MainActor (Track) -> Bool = { _ in true },
        localFile: @escaping @MainActor (Track.ID) -> URL? = { _ in nil },
        seed: UInt64 = 1
    ) {
        var settings = PlayerSettings()
        settings.preloadsNext = false
        settings.skipsLongTracks = false
        settings.skipsInstrumentals = false
        state = PlayerState(settings: settings, canPlay: canPlay, localFile: localFile, seed: seed)
    }

    convenience init(_ change: (inout PlayerSettings) -> Void) {
        self.init()
        self.change(change)
        effects = []
    }

    @discardableResult
    func send(_ event: PlayerEvent) -> [PlayerEffect] {
        let new = state.handle(event, at: now)
        effects += new
        return new
    }

    @discardableResult
    func change(_ change: (inout PlayerSettings) -> Void) -> [PlayerEffect] {
        var settings = state.settings
        change(&settings)
        return send(.change(settings))
    }

    /// Lets time pass and does what is due on the way.
    @discardableResult
    func wait(_ seconds: TimeInterval, sourceLocation: SourceLocation = #_sourceLocation) -> [PlayerEffect] {
        let before = effects.count
        let end = now.uptime + seconds
        while let delay = state.secondsUntilNextStep, state.now.uptime + delay <= end {
            guard delay > 0 else {
                Issue.record("Something stays due", sourceLocation: sourceLocation)
                break
            }
            move(state.now.uptime + delay - now.uptime)
            send(.timePassed)
        }
        move(end - now.uptime)
        return Array(effects[before...])
    }

    /// The device sleeps: nothing runs, and only the time of day goes on.
    func sleep(_ seconds: TimeInterval) { now.date += seconds }

    private func move(_ seconds: TimeInterval) {
        now.uptime += seconds
        now.date += seconds
    }

    // MARK: The engine

    var ticket: LoadTicket? {
        if case .loaded(let load) = state.stage { load.ticket } else { nil }
    }

    /// Reports something about the current load.
    @discardableResult
    func signal(_ signal: EngineSignal, sourceLocation: SourceLocation = #_sourceLocation) -> [PlayerEffect] {
        guard let ticket else {
            Issue.record("Nothing is loaded", sourceLocation: sourceLocation)
            return []
        }
        return send(.signal(ticket, signal))
    }

    /// Plays a list, up to the first sound.
    func start(_ entries: [QueueEntry], at index: Int = 0, sourceLocation: SourceLocation = #_sourceLocation) {
        send(.playList(entries, startingAt: index, shuffled: nil))
        signal(.playing(at: effects.loads.last?.start ?? 0), sourceLocation: sourceLocation)
    }

    /// Answers the last question.
    @discardableResult
    func answer(_ server: ServerState) -> [PlayerEffect] {
        send(.serverState(server, question: effects.questions.last ?? 0))
    }

    // MARK: What it shows

    var current: String? { state.queue.current?.name }
    var queue: [String] { state.queue.entries.names }
    var position: TimeInterval { state.clock.position(at: now) }
    var phase: PlaybackPhase { state.phase }
    var failure: PlaybackFailure.Outcome? { state.notices.failure?.outcome }
}
