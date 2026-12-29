import AVFoundation
import LoopbackServer
import RainyModel
import RainyPlayer
import Testing
@testable import RainyAudio

/// An engine without sound, and a log of what it reports.
@MainActor
final class Rig {
    struct Entry {
        let ticket: Int
        let signal: EngineSignal
        let time: ContinuousClock.Instant
    }

    private(set) var log: [Entry] = []
    private(set) var events: [SystemAudioEvent] = []
    private let muted: MutedPlayers
    private let engine: QueuePlayerEngine
    private var isCalling = false

    init(_ server: LoopbackServer, session: (any AudioSession)? = nil, fadeTime: FadeTime = .system) {
        let muted = MutedPlayers()
        self.muted = muted
        engine = QueuePlayerEngine(session: session, makePlayer: muted.make, fadeTime: fadeTime) {
            server.address(of: $0)
        }
        engine.onSignal = { [weak self] ticket, signal in
            guard let self else { return }
            #expect(isCalling == false, "\(signal) arrived while a method was running")
            log.append(Entry(ticket: ticket.number, signal: signal, time: .now))
        }
        engine.onSystemEvent = { [weak self] event in
            guard let self else { return }
            #expect(isCalling == false, "\(event) arrived while a method was running")
            events.append(event)
        }
    }

    /// The queue player the engine made last, and how many it has made. A preloaded transcode has one of its own.
    var player: AVQueuePlayer { muted.players[muted.players.count - 1] }
    var playersMade: Int { muted.players.count }

    /// Calls the engine. Every signal that comes before it returns is a failure.
    func call(_ body: (QueuePlayerEngine) -> Void) {
        isCalling = true
        body(engine)
        isCalling = false
    }

    func load(_ request: LoadRequest) { call { $0.load(request) } }
    func preload(_ request: LoadRequest) { call { $0.preload(request) } }

    func signals(_ ticket: Int) -> [EngineSignal] { log.filter { $0.ticket == ticket }.map(\.signal) }

    /// Signals other than `received`, whose number depends on the machine.
    var states: [EngineSignal] { log.map(\.signal).filter { $0 != .received } }

    func wait(
        for what: Comment,
        upTo limit: Duration = .seconds(20),
        at location: SourceLocation = #_sourceLocation,
        until isDone: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + limit
        while !isDone() {
            guard ContinuousClock.now < deadline else {
                Issue.record("""
                    Timed out waiting for \(what). \(log.map { "\($0.ticket): \($0.signal)" }) \
                    \(player.items().count) items, status \(player.timeControlStatus.rawValue), rate \(player.rate), \
                    at \(player.currentTime().seconds)
                    """, sourceLocation: location)
                throw Timeout()
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// Waits for the next signal of a kind after `count` earlier entries of the log, and returns its position.
    @discardableResult
    func next(
        _ kind: Kind,
        of ticket: Int = 1,
        after count: Int = 0,
        upTo limit: Duration = .seconds(20),
        at location: SourceLocation = #_sourceLocation
    ) async throws -> Entry {
        var found: Entry?
        try await wait(for: "\(kind) of \(ticket)", upTo: limit, at: location) {
            found = log.dropFirst(count).first { $0.ticket == ticket && kind.matches($0.signal) }
            return found != nil
        }
        return try #require(found)
    }

    /// Waits like `next` and checks the file time that the signal carries.
    @discardableResult
    func expect(
        _ kind: Kind,
        of ticket: Int = 1,
        after count: Int = 0,
        at time: TimeInterval,
        within tolerance: TimeInterval = 0.4,
        location: SourceLocation = #_sourceLocation
    ) async throws -> Entry {
        let entry = try await next(kind, of: ticket, after: count, at: location)
        #expect(near(entry.signal.position, time, within: tolerance), "\(entry.signal)", sourceLocation: location)
        return entry
    }

    /// Waits for `playing` and checks that the sound goes on from a file time. On a busy machine the report comes late,
    /// and the sound has moved on since `begin` by then.
    func expectPlaying(
        from time: TimeInterval,
        since begin: ContinuousClock.Instant,
        at rate: Double = 1,
        after count: Int,
        location: SourceLocation = #_sourceLocation
    ) async throws {
        let entry = try await next(.playing, after: count, at: location)
        let moved = try #require(entry.signal.position, sourceLocation: location) - time
        let passed = (entry.time - begin) / .seconds(1)
        #expect(moved > -0.1 && moved < passed * rate + 0.1, "\(moved) in \(passed) seconds", sourceLocation: location)
    }

    /// The player's clock, and when it showed that. With an interruption between the two it looks again.
    func readClock() -> (position: TimeInterval, time: ContinuousClock.Instant) {
        var reading = (position: 0.0, time: ContinuousClock.now)
        for _ in 1...20 {
            reading.time = .now
            reading.position = player.currentTime().seconds
            if .now - reading.time < .milliseconds(5) { break }
        }
        return reading
    }

    struct Timeout: Error {}

    enum Kind {
        case playing, stalled, received, paused, ended, failed

        func matches(_ signal: EngineSignal) -> Bool {
            switch (self, signal) {
            case (.playing, .playing), (.stalled, .stalled), (.received, .received), (.paused, .paused),
                 (.ended, .ended), (.failed, .failed): true
            default: false
            }
        }
    }
}

@MainActor
private final class MutedPlayers {
    var players: [AVQueuePlayer] = []

    func make() -> AVQueuePlayer {
        let player = AVQueuePlayer()
        player.isMuted = true
        players.append(player)
        return player
    }
}

extension EngineSignal {
    var position: TimeInterval? {
        switch self {
        case .playing(let time), .stalled(let time), .paused(let time), .ended(let time), .failed(_, let time): time
        case .received: nil
        }
    }

    var failure: EngineFailure? {
        if case .failed(let failure, _) = self { failure } else { nil }
    }
}

extension LoadRequest {
    static func original(
        _ ticket: Int = 1,
        _ track: Track.ID = "a",
        from start: TimeInterval = 0,
        to end: TimeInterval? = nil,
        gain: Float = 1
    ) -> LoadRequest {
        LoadRequest(ticket: LoadTicket(number: ticket), source: .original(track), start: start, end: end, gain: gain)
    }

    static func transcode(
        _ ticket: Int = 1,
        _ track: Track.ID = "a",
        from start: TimeInterval = 0,
        to end: TimeInterval? = nil,
        fileDuration: TimeInterval = 0
    ) -> LoadRequest {
        LoadRequest(
            ticket: LoadTicket(number: ticket),
            source: .transcode(track, Transcode(format: .aac, bitrate: 64), from: start),
            start: start,
            end: end,
            fileDuration: fileDuration
        )
    }

    static func radio(_ url: URL, ticket: Int = 1) -> LoadRequest {
        LoadRequest(ticket: LoadTicket(number: ticket), source: .radio(url))
    }
}

func near(_ time: TimeInterval?, _ expected: TimeInterval, within tolerance: TimeInterval = 0.4) -> Bool {
    time.map { abs($0 - expected) <= tolerance } ?? false
}
