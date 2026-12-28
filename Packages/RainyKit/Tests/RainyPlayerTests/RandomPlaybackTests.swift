import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

/// Thousands of random events against an engine and a server that behave as their interfaces say, also with signals
/// that arrive late. The network and the server come and go, and so do downloads. After each event the rules that
/// always hold are checked.
@MainActor
struct RandomPlaybackTests {
    @Test(arguments: UInt64(1)...100)
    func theRulesHoldWhateverHappens(seed: UInt64) {
        let simulation = Simulation(seed: seed)
        for step in 1...3000 {
            simulation.step()
            if let problem = simulation.problem {
                Issue.record("Seed \(seed), step \(step): \(problem)\n\(simulation.log)")
                return
            }
        }
        if !simulation.playsToTheEnd() {
            Issue.record("Seed \(seed) does not end: \(simulation.problem ?? "it goes on")\n\(simulation.log)")
        }
    }
}

@MainActor
private final class Simulation {
    private var random: SeededGenerator
    private var state: PlayerState
    private var now = Moment(uptime: 1000, date: Date(timeIntervalSince1970: 1_700_000_000))
    private var engine = Engine()
    /// Requests that have no answer yet.
    private var waiting: [PlayerEffect.Lookup: PlayerEffect] = [:]
    private var isSavingQueue = false
    private var isInterrupted = false
    /// The play that was reported last: how long it was heard, and whether it was submitted.
    private var play: (track: Track.ID, heard: TimeInterval, isSubmitted: Bool)?
    private var lastTicket = 0
    private var names = 0

    /// Whether the system has a network, and whether the server runs.
    private var hasNetwork = true
    private var isServerUp = true
    /// On the same Mac it answers also without a network.
    private let isServerNear: Bool
    private let files: Files
    private let hasDownloads: Bool
    private var reportedFiles: Set<URL> = []
    /// Uptimes of what the player started since the last sound and the last command.
    private var starts: [TimeInterval] = []
    /// Nothing goes wrong any more.
    private var isInOrder = false
    /// What played last since then.
    private var orderly: QueueEntry.ID?

    private var isServerThere: Bool { isServerUp && (hasNetwork || isServerNear) }

    /// What is downloaded. The player asks for it whenever it wants to.
    @MainActor
    private final class Files {
        var urls: [Track.ID: URL] = [:]
        /// Those that cannot be played.
        var broken: Set<URL> = []
    }

    private var history: [(uptime: TimeInterval, event: PlayerEvent, effects: [PlayerEffect])] = []
    private(set) var problem: String?

    /// The end of the sequence. The seed repeats all of it.
    var log: String {
        history.suffix(100).map { step in
            let effects = step.effects.map { String(describing: $0).prefix(80) }
            return "\(step.uptime) \(String(describing: step.event).prefix(200)) -> \(effects)"
        }.joined(separator: "\n")
    }

    /// What AVFoundation would do.
    private struct Engine {
        var load: LoadRequest?
        var preload: LoadRequest?
        var plays = false
        var hasSound = false
        var position: TimeInterval = 0
        /// Reported, but not yet delivered.
        var signals: [(LoadTicket, EngineSignal)] = []

        var end: TimeInterval {
            guard let load else { return 0 }
            return load.end ?? (load.fileDuration > 0 ? load.fileDuration : 100)
        }

        mutating func report(_ signal: EngineSignal) {
            if let load { signals.append((load.ticket, signal)) }
        }

        /// What a jump or a pause has overtaken is not told any more.
        mutating func forgetSound() {
            signals.removeAll { if case (_, .playing) = $0 { true } else { false } }
        }

        /// When the load has just ended, the preload plays at once.
        mutating func follow(with request: LoadRequest) {
            guard load == nil else { return preload = request }
            let plays = plays
            start(request)
            self.plays = plays
        }

        mutating func start(_ request: LoadRequest) {
            load = request
            preload = nil
            plays = true
            hasSound = false
            position = request.start
        }
    }

    init(seed: UInt64) {
        random = SeededGenerator(state: seed)
        var settings = PlayerSettings()
        settings.stopsWhenAway = seed.isMultiple(of: 3)
        settings.isInfinite = seed.isMultiple(of: 2)
        settings.replayGain = seed.isMultiple(of: 5) ? .off : .track
        isServerNear = seed.isMultiple(of: 7)
        let files = Files()
        self.files = files
        hasDownloads = !seed.isMultiple(of: 4)
        state = PlayerState(
            settings: settings, canPlay: { $0.suffix != "ape" }, localFile: { files.urls[$0] }, seed: seed
        )
        send(.deviceQueue(nil))
        send(.serverQueue(nil))
    }

    // MARK: Steps

    func step() {
        switch pick(0..<100) {
        case 0..<35: wait(pick([0.01, 0.3, 1, 4, 12, 25, 60]))
        case 35..<65: engineActs()
        case 65..<78: serverAnswers()
        case 78..<94: act(command())
        case 94..<96: changeConnection()
        case 96..<98: if hasDownloads { changeFiles() }
        default: send(systemEvent())
        }
        // Signals arrive in their order, but not always at once.
        if pick(0..<4) > 0 { deliverSignals() }
    }

    /// With everything in order, playback reaches the end of the queue.
    func playsToTheEnd() -> Bool {
        isInOrder = true
        isServerUp = true
        hasNetwork = true
        send(.networkChanged(isAvailable: true))
        send(.change(PlayerSettings()))
        send(.setSleep(nil))
        send(.system(.interruptionEnded(shouldResume: false)))
        send(.play)
        for _ in 1...1000 where problem == nil {
            deliverSignals()
            if !state.isPlaying { return true }
            serverAnswers(well: true)
            expectNextInOrder()
            if engine.plays, !engine.hasSound, engine.load != nil {
                engine.hasSound = true
                engine.report(.playing(at: engine.position))
            } else if state.queue.current?.isLive == true {
                send(.next)
            } else {
                wait(30)
            }
        }
        return false
    }

    private func wait(_ seconds: TimeInterval) {
        deliverSignals()
        let end = now.uptime + seconds
        while problem == nil, now.uptime < end {
            let due = state.secondsUntilNextStep.map { state.now.uptime + $0 } ?? .infinity
            let isLive = if case .radio = engine.load?.source { true } else { false }
            let engineEnds = engine.hasSound && !isLive
                ? now.uptime + max(0, engine.end - engine.position) / (engine.load?.rate ?? 1) : .infinity
            let next = min(end, due, engineEnds)
            let passed = next - now.uptime
            now.uptime = next
            now.date += passed
            if engine.hasSound {
                let rate = engine.load?.rate ?? 1
                engine.position += passed * rate
                play?.heard += passed * rate
            }
            if next == engineEnds { finishLoad() }
            deliverSignals()
            if next == due { send(.timePassed) }
        }
    }

    private func finishLoad() {
        engine.report(.ended(at: engine.position))
        engine.hasSound = false
        engine.load = nil
        guard let next = engine.preload else { return }
        engine.follow(with: next)
        if !isInOrder, pick(0..<8) == 0 { fail() } else { startSound() }
    }

    /// Whether data comes from there.
    private func delivers(_ source: PlaybackSource) -> Bool {
        switch source {
        case .file(let file): !files.broken.contains(file)
        case .radio: hasNetwork
        case .original, .transcode: isServerThere
        }
    }

    private func startSound() {
        guard let load = engine.load, engine.plays, !engine.hasSound else { return }
        guard delivers(load.source) else {
            // A connection that is gone can also be silent.
            if load.source.isFile || pick(0..<2) == 0 { fail() }
            return
        }
        engine.hasSound = true
        starts = []
        engine.report(.playing(at: engine.position))
    }

    private func fail() {
        guard let source = engine.load?.source else { return }
        let failures: [EngineFailure] = switch source {
        case .file: [.undecodable, .undecodable, .missing, .unreachable]
        case _ where !delivers(source): [.unreachable]
        default: [.unreachable, .unreachable, .unreachable, .missing, .busy, .undecodable, .forbidden, .unauthorized]
        }
        engine.report(.failed(pick(failures), at: engine.position))
        engine.load = nil
        engine.hasSound = false
    }

    private func engineActs() {
        guard engine.load != nil else { return }
        switch pick(0..<20) {
        case 0..<12: startSound()
        case 12..<14 where engine.plays && !engine.hasSound: engine.report(.received)
        case 14..<16 where engine.hasSound:
            engine.hasSound = false
            engine.report(.stalled(at: engine.position))
        case 16 where engine.hasSound:
            engine.plays = false
            engine.hasSound = false
            engine.report(.paused(at: engine.position))
        case 17: fail()
        case 18:
            guard let ready = engine.preload else { return }
            engine.preload = nil
            engine.signals.append((ready.ticket, .failed(pick([.unreachable, .undecodable]), at: 0)))
        case 19 where engine.hasSound && pick(0..<4) == 0: finishLoad()
        default: break
        }
    }

    private func deliverSignals() {
        while problem == nil, !engine.signals.isEmpty {
            let (ticket, signal) = engine.signals.removeFirst()
            send(.signal(ticket, signal))
        }
    }

    private func serverAnswers(well: Bool = false) {
        if isSavingQueue, well || pick(0..<2) == 0 {
            isSavingQueue = false
            send(.serverQueueSaved(well || pick(0..<4) > 0))
        }
        guard let lookup = waiting.keys.sorted(by: { "\($0)" < "\($1)" }).randomElement(using: &random),
              let request = waiting.removeValue(forKey: lookup) else { return }
        let isWell = isServerThere && (well || pick(0..<4) > 0)
        switch request {
        case .checkServer(let question):
            let trouble: [ServerState] = isServerThere ? [.unreachable, .unreachable, .signedOut] : [.unreachable]
            send(.serverState(isWell ? .reachable : pick(trouble), question: question))
        case .readBookmark(let track):
            send(.bookmark(isWell ? .success(pick([nil, 3, 100, 890])) : .failure(.failed), of: track))
        case .findSongs(let request):
            send(.songs(isWell && !well ? (0..<pick(0..<6)).map { _ in newTrack() } : nil, request: request.number))
        case .measureLoudness(let track):
            send(.loudness(isWell ? .success(Loudness(gain: -6, peak: 1)) : .failure(.busy(retryAfter: 3)), of: track))
        default: break
        }
    }

    // MARK: The listener and the system

    private func act(_ command: PlayerEvent) {
        starts = []
        send(command)
    }

    private func changeConnection() {
        if pick(0..<2) == 0 { return isServerUp.toggle() }
        hasNetwork = pick([true, false])
        send(.networkChanged(isAvailable: hasNetwork, isMetered: pick([true, false])))
    }

    /// Downloads come, go, and break. The player hears nothing of it.
    private func changeFiles() {
        guard let track = state.queue.entries.randomElement(using: &random)?.track?.id else { return }
        switch pick(0..<4) {
        case 0: files.urls[track] = nil
        case 1: if let file = files.urls[track] { files.broken.insert(file) }
        default:
            names += 1
            files.urls[track] = URL(filePath: "/\(names)")
        }
    }

    private func command() -> PlayerEvent {
        let ids = state.queue.entries.map(\.id)
        func some() -> Set<QueueEntry.ID> {
            Set((0..<pick(1..<4)).compactMap { _ in ids.randomElement(using: &random) })
        }
        switch pick(0..<46) {
        case 0..<4:
            return .playList(
                newEntries(pick(1..<9)), startingAt: pick([nil, 0, 2, 7]), shuffled: pick([nil, true, false])
            )
        case 4..<6: return .playNext(newEntries(pick(1..<3)))
        case 6..<8: return .addToQueue(newEntries(pick(1..<3)))
        case 8..<14: return .play
        case 14..<16: return .pause
        case 16: return .togglePlayPause
        case 17..<20: return .next
        case 20..<22: return .previous
        case 22: return .jump(to: ids.randomElement(using: &random) ?? UUID())
        case 23..<26: return .seek(to: pick([-5, 0, 20, 88, 170, 895, 2000]))
        case 26..<28: return .remove(some())
        case 28..<30: return .move(some(), before: pick([nil, ids.randomElement(using: &random)]))
        case 30: return pick(0..<4) == 0 ? .clearQueue : .clearUpcoming
        case 31..<33: return .setShuffled(pick([true, false]))
        case 33: return .setSleep(pick([.endOfEntry, nil]))
        case 34: return pick([.sleep(minutes: 1), .extendSleep(minutes: 1), .activity])
        case 35: return .putBackLeftOutSongs
        case 36: return .remote(pick([.play, .pause, .togglePlayPause, .stop, .next, .previous, .seek(to: 30)]))
        case 37: return pick([.enteredBackground, .connectionMayBeBack, .dismiss(.failure), .dismiss(.stop)])
        case 38: return .update(state.queue.entries.prefix(3).compactMap(\.track))
        case 39:
            let queue = serverQueue([newTrack(), newTrack()], position: 20)
            return .serverQueue(ServerQueueContent(queue: queue, segments: [:]))
        case 40: return .takeServerQueue
        case 41: return .skip(by: pick([-15, 30]))
        default:
            var settings = state.settings
            switch pick(0..<9) {
            case 0:
                settings.quality = pick(StreamQuality.allCases)
                settings.meteredQuality = pick(StreamQuality.allCases)
            case 1: settings.repeatMode = pick(RepeatMode.allCases)
            case 2: settings.isInfinite.toggle()
            case 3: settings.preloadsNext.toggle()
            case 4: settings.volume = pick([0, 0.5, 1])
            case 5: settings.replayGain = pick(ReplayGainMode.allCases)
            case 6: settings.isMuted.toggle()
            case 7: settings.episodeSpeed = pick(PlayerSettings.episodeSpeeds)
            default: settings.skipsLongTracks.toggle()
            }
            return .change(settings)
        }
    }

    private func systemEvent() -> PlayerEvent {
        if isInterrupted {
            isInterrupted = false
            return .system(.interruptionEnded(shouldResume: pick(0..<4) > 0))
        }
        if engine.hasSound { engine.hasSound = false }
        engine.plays = false
        guard pick(0..<3) > 0 else { return .system(.outputLost) }
        isInterrupted = true
        return .system(.interruptionBegan)
    }

    private func newTrack() -> Track {
        names += 1
        return track("t\(names)", duration: pick([30, 90, 180, 700, 0])) {
            $0.suffix = names.isMultiple(of: 7) ? "ape" : "mp3"
            $0.program = names.isMultiple(of: 5)
            if $0.program { $0.duration = 900 }
            if hasDownloads, pick(0..<3) == 0 { files.urls[$0.id] = URL(filePath: "/\(names)") }
        }
    }

    private func newEntries(_ count: Int) -> [QueueEntry] {
        (0..<count).map { _ in
            switch pick(0..<12) {
            case 0: station()
            case 1: song()
            default: QueueEntry(newTrack())
            }
        }
    }

    private func pick(_ range: Range<Int>) -> Int { Int.random(in: range, using: &random) }
    private func pick<Value>(_ values: [Value]) -> Value { values.randomElement(using: &random)! }

    // MARK: Checks

    private func send(_ event: PlayerEvent) {
        guard problem == nil else { return }
        let effects = state.handle(event, at: now)
        history.append((now.uptime, event, effects))
        effects.forEach(run)
        check(effects)
    }

    private func expect(_ condition: Bool, _ rule: @autoclosure () -> String) {
        if !condition, problem == nil { problem = rule() }
    }

    private func run(_ effect: PlayerEffect) {
        switch effect {
        case .load(let request):
            expect(request.ticket.number > lastTicket, "A ticket is used once")
            lastTicket = request.ticket.number
            expectReachable(request.source)
            noteStart()
            engine.start(request)
        case .preload(let request):
            expect(request.ticket.number > lastTicket, "A ticket is used once")
            lastTicket = request.ticket.number
            expectReachable(request.source)
            expect(engine.preload == nil || !engine.signals.isEmpty, "One preload at a time")
            engine.follow(with: request)
        case .cancelPreload: engine.preload = nil
        case .play:
            expect(engine.load != nil || !engine.signals.isEmpty, "Only what is loaded can play")
            engine.plays = true
            engine.forgetSound()
        case .pause:
            engine.plays = false
            engine.hasSound = false
        case .stop:
            engine.load = nil
            engine.preload = nil
            engine.plays = false
            engine.hasSound = false
        case .setRate(let rate, let ticket):
            expect(engine.load?.ticket == ticket || !engine.signals.isEmpty, "Only the current load gets another rate")
            if engine.load?.ticket == ticket { engine.load?.rate = rate }
        case .seek(let position):
            expect(position >= 0, "No position is before the start")
            engine.position = position
            engine.hasSound = false
            engine.forgetSound()
        case .checkServer:
            noteStart()
            ask(.server, effect)
        case .reportBrokenFile(let file, _):
            expect(reportedFiles.insert(file).inserted, "A file is reported once")
        case .readBookmark: ask(.bookmark, effect)
        case .findSongs: ask(.songs, effect)
        case .measureLoudness: ask(.loudness, effect)
        case .cancel(let lookup): waiting[lookup] = nil
        case .saveServerQueue:
            expect(!isSavingQueue, "One save at a time")
            isSavingQueue = true
        case .reportNowPlaying(let track): play = (track, 0, false)
        case .submitPlay(let track, _):
            expect(play?.track == track, "What was submitted was playing")
            expect(play?.isSubmitted == false, "A play is submitted once")
            let duration = state.queue.current?.duration ?? 0
            let threshold = duration > 0 ? min(240, duration / 2) : 240
            expect((play?.heard ?? 0) > threshold - 0.01, "A play was heard for long enough: \(play?.heard ?? 0)")
            play?.isSubmitted = true
        default: break
        }
    }

    private func ask(_ lookup: PlayerEffect.Lookup, _ effect: PlayerEffect) {
        expect(waiting[lookup] == nil, "One question at a time: \(lookup)")
        waiting[lookup] = effect
    }

    /// What is known to be away is not loaded.
    private func expectReachable(_ source: PlaybackSource) {
        switch source {
        case .file(let file): expect(!reportedFiles.contains(file), "A broken file is not used again")
        case .radio: expect(state.hasNetwork, "No station is loaded without a network")
        case .original, .transcode: expect(!state.isServerAway, "Nothing is loaded from a server that is away")
        }
    }

    /// Whatever goes wrong, the player does not go round in circles.
    private func noteStart() {
        starts.append(now.uptime)
        expect(starts.suffix(50).count { now.uptime - $0 < 1 } < 50, "Nothing repeats as fast as it can")
    }

    /// Whether an entry plays although the server is away.
    private func playsAlone(_ entry: QueueEntry) -> Bool {
        guard let track = entry.track else { return state.hasNetwork }
        return track.suffix != "ape" && !state.undecodable.contains(track.id)
            && files.urls[track.id].map { !reportedFiles.contains($0) } ?? false
    }

    /// The server answers again: no entry is passed over any more.
    private func expectNextInOrder() {
        guard !state.isServerAway, state.isPlaying, let current = state.queue.current?.id else { return orderly = nil }
        let ids = state.queue.entries.map(\.id)
        if let orderly, orderly != current, let before = ids.firstIndex(of: orderly) {
            expect(ids.dropFirst(before + 1).first == current, "Playback goes on in order")
        }
        orderly = current
    }

    private func check(_ effects: [PlayerEffect]) {
        let queue = state.queue
        let ids = Set(queue.entries.map(\.id))
        expect(ids.count == queue.entries.count, "Every entry is there once")
        expect(
            queue.currentIndex.map(queue.entries.indices.contains) ?? queue.entries.isEmpty,
            "The current entry is queued"
        )
        if let order = queue.originalOrder {
            expect(order.count == ids.count && Set(order) == ids, "Both orders have the same entries")
        }

        let position = state.clock.position(at: now)
        let end = queue.current?.duration ?? .infinity
        expect(position >= 0 && position <= end, "The position is in the entry: \(position)")
        expect(state.secondsUntilNextStep ?? 1 > 0.0001, "Nothing stays due")

        if state.isPlaying {
            expect(queue.current != nil, "Something plays")
            expect(state.stage != .idle, "Playback is on its way")
            expect(
                state.clock.isRunning || state.secondsUntilNextStep != nil || waiting[.server] != nil,
                "Waiting comes to an end"
            )
        } else {
            expect(!state.clock.isRunning, "The clock stands still while paused")
            expect(waiting[.bookmark] == nil, "Nothing is waited for while paused")
            for effect in effects {
                switch effect {
                case .load, .preload, .play, .readBookmark, .measureLoudness:
                    expect(false, "Nothing starts while paused: \(effect)")
                default: break
                }
            }
        }

        if case .recovering(let recovery) = state.stage, recovery.unanswered > 0, state.report.startedAt == nil,
           let index = queue.currentIndex, let current = queue.current {
            let others = queue.entries[(index + 1)...]
                + (state.settings.repeatMode == .all ? queue.entries[...index] : [])
            let isStation = current.isLive && state.hasNetwork
            expect(
                !others.contains { playsAlone($0) && !(isStation && $0.isLive) },
                "Nobody waits while something else can play"
            )
        }

        if case .loaded(let load) = state.stage {
            expect(load.wait == nil || !state.clock.isRunning, "What has sound does not wait")
            expect(state.clock.isRunning || load.wait != nil || !state.isPlaying, "What has no sound waits")
            let speed = queue.current?.isEpisode == true ? state.settings.episodeSpeed : 1
            expect(load.rate == speed, "Only an episode has a speed of its own")
            if engine.signals.isEmpty {
                expect(engine.load?.rate == load.rate, "The engine plays at that rate")
                expect(engine.load?.ticket == load.ticket, "The engine has what the player thinks")
                expect(engine.plays == state.isPlaying, "The engine does what the listener wants")
                expect(engine.hasSound == state.clock.isRunning, "The clock runs with the sound")
            }
        } else if engine.signals.isEmpty {
            expect(engine.load == nil, "Nothing else is loaded")
        }
        if engine.signals.isEmpty {
            expect(engine.preload?.ticket == state.preload?.load.ticket, "The preload is known")
        }
        if let preload = state.preload {
            expect(preload.entry == state.following?.id, "The preload is what plays next")
        }

        if let entry = queue.current, let shown = state.shown {
            let expected = shown.info.position + (shown.info.isPlaying ? (now.uptime - shown.at) * shown.info.rate : 0)
            let isAtEnd = position == entry.duration
            expect(shown.info.title == entry.title, "The lock screen shows the current entry")
            expect(shown.info.isPlaying == state.clock.isRunning, "The lock screen knows whether there is sound")
            expect(abs(expected - position) < 0.51 || isAtEnd, "The lock screen shows the position")
        } else {
            expect(queue.current == nil && state.shown == nil, "The lock screen is empty with the queue")
        }
    }
}
