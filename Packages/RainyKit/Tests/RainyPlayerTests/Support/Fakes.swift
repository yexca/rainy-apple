import Foundation
import RainyModel
import Synchronization
import Testing
@testable import RainyPlayer

/// Lets other tasks run until something is true. Nobody here waits for anything but them, so the limit is the time the
/// process works, which does not depend on what else the machine does.
@MainActor
func until(_ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
    let work = { clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) / 1_000_000_000 }
    let deadline = work() + 60
    while !condition() {
        guard work() < deadline else {
            Issue.record("It never happened", sourceLocation: sourceLocation)
            return
        }
        await Task.yield()
    }
}

@MainActor
final class FakeEngine: AudioEngine {
    var onSignal: (@MainActor (LoadTicket, EngineSignal) -> Void)?
    var onSystemEvent: (@MainActor (SystemAudioEvent) -> Void)?

    enum Call: Equatable {
        case load(PlaybackSource, start: TimeInterval), preload(PlaybackSource), cancelPreload
        case play, pause, stop, seek(TimeInterval), setGain(Float), setRate(Double), setVolume(Float)
    }

    private(set) var calls: [Call] = []
    private(set) var ticket: LoadTicket?
    var whenLoading: () -> Void = {}

    func canPlay(_ track: Track) -> Bool { true }

    func load(_ request: LoadRequest) {
        ticket = request.ticket
        calls.append(.load(request.source, start: request.start))
        whenLoading()
    }
    func preload(_ request: LoadRequest) { calls.append(.preload(request.source)) }
    func cancelPreload() { calls.append(.cancelPreload) }
    func play() { calls.append(.play) }
    func pause() { calls.append(.pause) }
    func stop() { calls.append(.stop) }
    func seek(to time: TimeInterval) { calls.append(.seek(time)) }
    func setGain(_ gain: Float, for ticket: LoadTicket, over duration: TimeInterval) { calls.append(.setGain(gain)) }
    func setRate(_ rate: Double, for ticket: LoadTicket) { calls.append(.setRate(rate)) }
    func setVolume(_ volume: Float, over duration: TimeInterval) { calls.append(.setVolume(volume)) }

    func signal(_ signal: EngineSignal) {
        if let ticket { onSignal?(ticket, signal) }
    }
}

@MainActor
final class FakeControls: MediaControls {
    var onCommand: (@MainActor (RemoteCommand) -> Void)?
    private(set) var shown: NowPlayingInfo?

    func show(_ info: NowPlayingInfo?) { shown = info }
}

/// Holds up requests until it is opened. One that is cancelled goes on at once.
final class Gate: Sendable {
    /// Nil once it is open.
    private let waiting = Mutex<[AsyncStream<Never>.Continuation]?>([])

    func open() {
        waiting.withLock {
            $0?.forEach { $0.finish() }
            $0 = nil
        }
    }

    func pass() async {
        // Each has a stream of its own, because cancelling whoever reads a stream ends it for all.
        let (stream, continuation) = AsyncStream<Never>.makeStream()
        waiting.withLock { $0 == nil ? continuation.finish() : $0?.append(continuation) }
        for await _ in stream {}
    }
}

/// A server that answers as `answers` says and remembers what it was asked.
final class FakeServices: PlayerServices {
    enum Call: Equatable {
        case check, nowPlaying(Track.ID), play(Track.ID), readBookmark(Track.ID), bookmark(TimeInterval?, Track.ID)
        case readQueue, saveQueue([Track.ID]), segments(Track.ID), songs([Track.ID]), loudness(Track.ID)
        case brokenFile(URL, Track.ID)
    }

    struct Answers {
        var state = ServerState.reachable
        var bookmark: TimeInterval?
        var queue: ServerQueue?
        var segments: [Track.ID: [TrackSegment]] = [:]
        var songs: [Track]?
        var files: [Track.ID: URL] = [:]
        /// Whether what is saved arrives.
        var takesWrites = true
        /// What a request waits for before it is answered.
        var gate: @Sendable (Call) -> Gate? = { _ in nil }
    }

    private let answers = Mutex(Answers())
    private let log = Mutex<(asked: [Call], answered: [Call], cancelled: [Call])>(([], [], []))

    var asked: [Call] { log.withLock { $0.asked } }
    var answered: [Call] { log.withLock { $0.answered } }
    var cancelled: [Call] { log.withLock { $0.cancelled } }

    func answer(_ change: (inout Answers) -> Void) { answers.withLock { change(&$0) } }

    private func receive(_ call: Call) async -> Answers {
        log.withLock { $0.asked.append(call) }
        await answers.withLock { $0.gate(call) }?.pass()
        let isCancelled = Task.isCancelled
        log.withLock { isCancelled ? $0.cancelled.append(call) : $0.answered.append(call) }
        return answers.withLock { $0 }
    }

    func localFile(for track: Track.ID) -> URL? { answers.withLock { $0.files[track] } }
    func localFileIsBroken(_ file: URL, of track: Track.ID) {
        log.withLock { $0.asked.append(.brokenFile(file, track)) }
    }
    func checkServer() async -> ServerState { await receive(.check).state }
    func reportNowPlaying(_ track: Track.ID) async { _ = await receive(.nowPlaying(track)) }
    func submitPlay(of track: Track.ID, startedAt: Date) async { _ = await receive(.play(track)) }
    func bookmark(for track: Track.ID) async throws(ServiceError) -> TimeInterval? {
        await receive(.readBookmark(track)).bookmark
    }
    func setBookmark(_ position: TimeInterval?, for track: Track.ID) async throws(ServiceError) {
        guard await receive(.bookmark(position, track)).takesWrites else { throw .failed }
    }
    func serverQueue() async throws(ServiceError) -> ServerQueue { try found(await receive(.readQueue).queue) }
    func saveQueue(_ queue: ServerQueueUpdate) async throws(ServiceError) {
        guard await receive(.saveQueue(queue.trackIds)).takesWrites else { throw .failed }
    }
    func segments(of track: Track.ID) async throws(ServiceError) -> [TrackSegment] {
        await receive(.segments(track)).segments[track] ?? []
    }
    func songs(like seeds: [Track.ID], excluding: [Track.ID], limit: Int) async throws(ServiceError) -> [Track] {
        try found(await receive(.songs(seeds)).songs)
    }
    func loudness(of track: Track.ID) async throws(ServiceError) -> Loudness {
        _ = await receive(.loudness(track))
        throw .failed
    }

    private func found<Value>(_ value: Value?) throws(ServiceError) -> Value {
        guard let value else { throw .failed }
        return value
    }
}

final class FakeArchive: QueueArchive {
    struct Content {
        var queue: ArchivedQueue?
        var place: ArchivedPlace?
        var flushes = 0
        var isCleared = false
    }

    private let content: Mutex<Content>

    init(_ queue: ArchivedQueue? = nil) { content = Mutex(Content(queue: queue)) }

    var now: Content { content.withLock { $0 } }

    func load() async -> ArchivedQueue? { now.queue }
    func save(_ queue: ArchivedQueue) { content.withLock { $0.queue = queue } }
    func save(_ place: ArchivedPlace) { content.withLock { $0.place = place } }
    func flush() async { content.withLock { $0.flushes += 1 } }
    func clear() async { content.withLock { $0 = Content(isCleared: true) } }
}

/// A clock that stands still until a test moves it.
@MainActor
final class ManualTime {
    private(set) var now = Moment(uptime: 1000, date: Date(timeIntervalSince1970: 1_700_000_000))
    private var sleepers: [UUID: (until: TimeInterval, continuation: CheckedContinuation<Void, Never>)] = [:]

    var source: TimeSource {
        TimeSource(now: { self.now }, sleep: { try await self.sleep($0) })
    }

    /// Wakes up whoever sleeps until then.
    func advance(by seconds: TimeInterval) async {
        await until { !sleepers.isEmpty }
        now.uptime += seconds
        now.date += seconds
        for (id, sleeper) in sleepers where sleeper.until <= now.uptime {
            sleepers[id] = nil
            sleeper.continuation.resume()
        }
    }

    private func sleep(_ seconds: TimeInterval) async throws {
        let id = UUID()
        let end = now.uptime + seconds
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled { continuation.resume() } else { sleepers[id] = (end, continuation) }
            }
        } onCancel: {
            Task { @MainActor in self.sleepers.removeValue(forKey: id)?.continuation.resume() }
        }
        try Task.checkCancellation()
    }
}
