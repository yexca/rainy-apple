import AVFoundation
import Observation
import RainyModel
import RainyPlayer

/// Where the server serves a track, and the cookies that authorize the request.
public struct StreamAddress: Sendable {
    public var url: URL
    public var cookies: [HTTPCookie]

    public init(url: URL, cookies: [HTTPCookie] = []) {
        self.url = url
        self.cookies = cookies
    }
}

/// Plays with an `AVQueuePlayer`. The platform behavior it works around is described in `docs/audio-engine.md`.
///
/// Nothing the queue player does is taken from the event that announced it: events only cause a look at its present
/// state. They arrive in turns of their own on the main actor, so no signal is sent while a method here is running.
@MainActor
public final class QueuePlayerEngine: AudioEngine {
    public var onSignal: (@MainActor (LoadTicket, EngineSignal) -> Void)?
    public var onSystemEvent: (@MainActor (SystemAudioEvent) -> Void)?

    private enum Upcoming {
        /// Either behind the current item, or in a player of its own that takes over.
        case queued(Load, in: AVQueuePlayer)
        /// The current item plays on into it. The observer fires where the one ends and the other begins.
        case continuing(LoadRequest, boundary: Any)
    }

    /// What was last reported about the current load.
    private enum Report { case nothing, playing, stalled }

    private var player: AVQueuePlayer
    private var current: Load?
    private var upcoming: Upcoming?
    /// Whether the current load is supposed to play.
    private var isWanted = false
    private var reported = Report.nothing
    private var lastReceived: ContinuousClock.Instant?
    private var volume = Ramp(1)

    private let makePlayer: @MainActor () -> AVQueuePlayer
    private let locate: @MainActor (PlaybackSource) -> StreamAddress
    private let session: (any AudioSession)?
    private let fadeTime: FadeTime
    private var isSessionActive = false

    private var watchingPlayer: Task<Void, Never>?
    private var watchingSession: Task<Void, Never>?
    private var activating: Task<Void, Never>?
    private var fading: Task<Void, Never>?
    /// Checks that take a moment before something is reported. A new state of affairs cancels them.
    private var listening: Task<Void, Never>?
    private var doubting: Task<Void, Never>?
    private var correcting: Task<Void, Never>?

    /// Has to happen before the process creates its first player object.
    private static let observation: Void = { AVPlayer.isObservationEnabled = true }()

    /// - Parameter locate: Finds an `original` or a `transcode` on the server. It is not asked about other sources, so
    ///   the session never reaches a radio station.
    public convenience init(locate: @escaping @MainActor (PlaybackSource) -> StreamAddress) {
        #if os(macOS)
        self.init(session: nil, locate: locate)
        #else
        self.init(session: SystemAudioSession(), locate: locate)
        #endif
    }

    init(
        session: (any AudioSession)?,
        makePlayer: @escaping @MainActor () -> AVQueuePlayer = { AVQueuePlayer() },
        fadeTime: FadeTime = .system,
        locate: @escaping @MainActor (PlaybackSource) -> StreamAddress
    ) {
        _ = Self.observation
        self.session = session
        self.makePlayer = makePlayer
        self.fadeTime = fadeTime
        self.locate = locate
        player = makePlayer()
        watchPlayer()
        guard let session else { return }
        watchingSession = Task { [weak self, events = session.events] in
            for await event in events { self?.handle(event) }
        }
    }

    isolated deinit {
        stop()
        watchingPlayer?.cancel()
        watchingSession?.cancel()
        fading?.cancel()
    }

    // MARK: - AudioEngine

    public func canPlay(_ track: Track) -> Bool { track.isDecodable }

    public func load(_ request: LoadRequest) {
        cancelPreload()
        if player.status == .failed { change(to: makePlayer()) }
        current = makeLoad(request, at: request.start)
        reset()
        fillQueue()
        adjustVolume()
        adjustRate()
        play()
    }

    public func preload(_ request: LoadRequest) {
        cancelPreload()
        guard let current else { return }
        if canContinue(current, into: request) {
            let boundary = NSValue(time: current.itemTime(request.start))
            let observer = player.addBoundaryTimeObserver(forTimes: [boundary], queue: .main) { [weak self] in
                MainActor.assumeIsolated { self?.crossBoundary() }
            }
            current.stop(at: request.end)
            upcoming = .continuing(request, boundary: observer)
        } else {
            let next = makeLoad(request, at: request.start)
            // Behind another item, a transcode would not be buffered before its turn. And a queue player has one rate
            // for all of its items.
            let isApart = next.isTranscode || request.rate != current.request.rate
            let queue = isApart ? makePlayer() : player
            queue.insert(next.item, after: nil)
            upcoming = .queued(next, in: queue)
        }
    }

    public func cancelPreload() {
        switch upcoming {
        case .queued(let next, let queue):
            queue.remove(next.item)
        case .continuing(_, let boundary):
            player.removeTimeObserver(boundary)
            current?.stop(at: current?.request.end)
        case nil:
            break
        }
        upcoming = nil
    }

    public func play() {
        guard let current else { return }
        isWanted = true
        if current.isSeeking { doubtSeek(current) }
        if current.needsNewItem { renewItem() } else { start() }
    }

    public func pause() {
        isWanted = false
        reset()
        player.pause()
        guard let current, current.isLive else { return }
        // A paused station would play on from where it was, not live.
        current.jump(to: 0)
        current.needsNewItem = true
        player.removeAllItems()
    }

    public func stop() {
        cancelPreload()
        isWanted = false
        reset()
        player.pause()
        player.removeAllItems()
        current = nil
    }

    public func seek(to time: TimeInterval) {
        guard let current, !current.isLive else { return }
        let time = max(time, 0)
        // The other song may no longer follow without a gap, or it may again.
        var next: LoadRequest?
        if case .continuing(let request, _) = upcoming { next = request }
        if next != nil { cancelPreload() }
        defer { if let next { preload(next) } }

        reset()
        current.jump(to: time)
        let isQueued = player.currentItem === current.item
        current.needsNewItem = !isQueued || current.isTranscode && !current.isBuffered(at: time)
        if current.needsNewItem {
            if isWanted { renewItem() }
        } else {
            move(current)
        }
    }

    public func setGain(_ gain: Float, for ticket: LoadTicket, over duration: TimeInterval) {
        if let current, current.request.ticket == ticket {
            current.request.gain = gain
            current.gain.move(to: gain, over: duration, at: fadeTime.now())
            adjustVolume()
        } else if case .queued(let next, _) = upcoming, next.request.ticket == ticket {
            next.request.gain = gain
            next.gain = Ramp(gain)
        } else if case .continuing(var next, let boundary) = upcoming, next.ticket == ticket {
            next.gain = gain
            upcoming = .continuing(next, boundary: boundary)
        }
    }

    public func setRate(_ rate: Double, for ticket: LoadTicket) {
        guard let current, current.request.ticket == ticket else { return }
        current.request.rate = rate
        adjustRate()
        correcting?.cancel()
        correcting = nil
        // While paused, this would start it.
        if player.rate != 0 { player.rate = reported == .playing ? Float(rate) : player.defaultRate }
        if reported == .playing { watchRate(of: current) }
        if case .queued(let next, let queue) = upcoming, queue === player, next.request.rate != rate {
            preload(next.request)
        }
    }

    public func setVolume(_ volume: Float, over duration: TimeInterval) {
        self.volume.move(to: volume, over: duration, at: fadeTime.now())
        adjustVolume()
    }

    // MARK: - Items

    private func makeLoad(_ request: LoadRequest, at start: TimeInterval) -> Load {
        var origin: TimeInterval = 0
        let asset: AVURLAsset
        switch request.source {
        case .file(let url), .radio(let url):
            asset = AVURLAsset(url: url)
        case .original:
            asset = AVURLAsset(at: locate(request.source))
        case .transcode(let track, let transcode, _):
            // It cannot be sought before it has arrived, so it always starts where the sound does.
            origin = start
            asset = AVURLAsset(at: locate(.transcode(track, transcode, from: start)))
        }
        let load = Load(request, asset: asset, origin: origin, start: start)
        load.watch { [weak self] in self?.handle($1, of: $0) }
        return load
    }

    private func fillQueue() {
        player.removeAllItems()
        if let current { player.insert(current.item, after: nil) }
        if case .queued(let next, let queue) = upcoming, queue === player { player.insert(next.item, after: nil) }
    }

    /// Goes on from `start` of the current load with a new item.
    private func renewItem() {
        guard let old = current else { return }
        // It continues in the item that goes away.
        var next: LoadRequest?
        if case .continuing(let request, _) = upcoming { next = request }
        if next != nil { cancelPreload() }
        defer { if let next { preload(next) } }

        let load = makeLoad(old.request, at: old.start)
        load.gain = old.gain
        load.wasHeard = old.wasHeard
        current = load
        reset()
        fillQueue()
        start()
    }

    private func move(_ load: Load) {
        load.isSeeking = true
        let seek = load.seeks
        let time = load.itemTime(load.start)
        // The item's clock would run on without sound while it waits for data, and playback would start late in it. A
        // transcode that is sought at more than its own speed gets stuck, so it starts again as after a load.
        if !load.isBuffered(at: load.start) || load.isTranscode && player.rate > 1 { player.pause() }
        load.item.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak load] arrived in
            Task { @MainActor in
                guard let self, let load, load === self.current, load.seeks == seek else { return }
                load.isSeeking = false
                load.needsNewItem = !arrived && load.isTranscode
                guard self.isWanted else { return }
                self.play()
                self.look()
            }
        }
        doubtSeek(load)
    }

    /// A seek that takes longer than a moment waits for data.
    private func doubtSeek(_ load: Load) {
        let seek = load.seeks
        Task { [weak self, weak load] in
            try? await Task.sleep(for: .milliseconds(200))
            guard let self, let load, load === self.current, load.seeks == seek, load.isSeeking else { return }
            if self.isWanted { self.reportStall() }
        }
    }

    /// Whether `next` is what the current item plays anyway once it is past the end of the current load.
    private func canContinue(_ load: Load, into next: LoadRequest) -> Bool {
        guard let end = load.request.end, abs(next.start - end) < 0.05,
              // Any closer, and the item may stop before it hears of its new end.
              load.position < end - 0.5,
              player.currentItem === load.item, !load.needsNewItem, load.request.rate == next.rate
        else { return false }
        return switch (load.request.source, next.source) {
        case (.transcode(let track, let transcode, _), .transcode(let nextTrack, let nextTranscode, _)):
            track == nextTrack && transcode == nextTranscode
        case (let source, let nextSource):
            source == nextSource
        }
    }

    // MARK: - Starting

    private func start() {
        guard let session, !isSessionActive else { return run() }
        guard activating == nil else { return }
        activating = Task { [weak self] in
            let isActive = (try? await session.activate()) != nil
            guard let self else { return }
            self.activating = nil
            self.isSessionActive = isActive
            guard self.isWanted, self.current != nil else { return }
            if isActive { self.run() } else { self.reportPause() }
        }
    }

    /// A seek under way starts the player when it arrives.
    private func run() {
        if current?.isSeeking != true { player.play() }
    }

    private func change(to other: AVQueuePlayer) {
        player.removeAllItems()
        player = other
        watchPlayer()
        adjustVolume()
        adjustRate()
    }

    /// Sets what `play()` starts with. A stream without a length fails when it starts any faster than it is, but once
    /// it plays, it can be: `reportPlaying` does that.
    private func adjustRate() {
        let rate = current?.request.rate ?? 1
        player.defaultRate = Float(current?.isTranscode == true ? min(rate, 1) : rate)
    }

    // MARK: - Watching

    private func watchPlayer() {
        watchingPlayer?.cancel()
        let player = player
        watchingPlayer = Task { [weak self] in
            // The next item often becomes the current one only after the last one has reported its end.
            let changes = Observations {
                (
                    player.timeControlStatus, player.reasonForWaitingToPlay, player.rate,
                    player.currentItem.map(ObjectIdentifier.init)
                )
            }
            for await _ in changes { self?.look() }
        }
    }

    /// Compares what the queue player does with what was last reported.
    private func look() {
        guard isWanted, activating == nil,
              // Otherwise the current load just ended or failed, and its own event is on the way.
              let current, player.currentItem === current.item
        else { return }
        switch player.timeControlStatus {
        case .playing:
            if reported != .playing {
                if !current.isSeeking { listen(to: current) }
            } else if current.isFastTranscode || player.rate != Float(current.request.rate) {
                watchRate(of: current)
            }
        case .waitingToPlayAtSpecifiedRate:
            // The other reason, evaluating the buffering rate, is over in a moment, data or not.
            if player.reasonForWaitingToPlay == .toMinimizeStalls { reportStall() }
        case .paused:
            if !current.isSeeking { doubtPause() }
        @unknown default:
            break
        }
    }

    /// Reports `playing` once the position moves, up to 150 ms after the queue player says that it plays.
    private func listen(to load: Load) {
        guard listening == nil else { return }
        let silent = load.item.currentTime()
        listening = Task { [weak self, weak load] in
            var begin = ContinuousClock.now
            repeat {
                try? await Task.sleep(for: .milliseconds(10))
                guard !Task.isCancelled, let self, let load else { return }
                // It has to wait after all, which is not being stuck.
                guard self.player.timeControlStatus == .playing else { begin = .now; continue }
                if load.item.currentTime() != silent { return self.reportPlaying(load) }
                // The queue player can get stuck at the start of the next item and still say that it plays.
                if load.tookOver, .now - begin > .milliseconds(500) { return self.renewItem() }
            } while true
        }
    }

    /// A transcode can refuse to play faster, and goes on at its own speed. And after a change of the rate, any item
    /// can stand still although the queue player says that it plays. Both are over when it is told again, a moment
    /// later.
    private func watchRate(of load: Load) {
        guard correcting == nil else { return }
        correcting = Task { [weak self, weak load] in
            var good = 0
            // One that never takes its rate is left alone after some seconds.
            for _ in 1...20 {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, let self, let load else { return }
                // Paused or waiting, it gets the rate with the next `playing`.
                guard self.player.timeControlStatus == .playing, !load.isSeeking else { continue }
                let rate = Float(load.request.rate)
                if self.player.rate != rate {
                    self.player.rate = rate
                } else if load.item.timebase?.rate == 0 {
                    self.player.pause()
                    self.player.play()
                } else {
                    good += 1
                    if good == 2 { return self.correcting = nil }
                    continue
                }
                good = 0
            }
        }
    }

    /// A pause counts once nothing has moved for a second. The system's reason for it, such as an interruption, can
    /// arrive after it, and the queue player goes through quick pausing and playing once more some time later.
    private func doubtPause() {
        guard doubting == nil else { return }
        doubting = Task { [weak self] in
            var position: TimeInterval?
            repeat {
                position = self?.current?.position
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                guard self.player.timeControlStatus == .paused else { return self.doubting = nil }
            } while self?.current?.position != position
            self?.reportPause()
        }
    }

    /// Nothing that was reported or is being checked holds any longer.
    private func reset() {
        reported = .nothing
        lastReceived = nil
        listening?.cancel()
        listening = nil
        doubting?.cancel()
        doubting = nil
        correcting?.cancel()
        correcting = nil
    }

    // MARK: - Reporting

    private func reportPlaying(_ load: Load) {
        reset()
        load.isSettled = true
        load.wasHeard = true
        reported = .playing
        let rate = Float(load.request.rate)
        if player.rate != rate { player.rate = rate }
        onSignal?(load.request.ticket, .playing(at: load.position))
    }

    private func reportStall() {
        guard let current, current.wasHeard, reported != .stalled else { return }
        reset()
        reported = .stalled
        onSignal?(current.request.ticket, .stalled(at: current.position))
    }

    private func reportPause() {
        guard let current else { return }
        isWanted = false
        reset()
        // Whatever comes late cannot start it again.
        player.pause()
        onSignal?(current.request.ticket, .paused(at: current.position))
    }

    private func handle(_ event: Load.Event, of load: Load) {
        // What becomes of an item that is to be replaced does not matter.
        guard !load.needsNewItem else { return }
        switch event {
        case .received:
            guard load === current, isWanted, reported != .playing else { return }
            if let lastReceived, .now - lastReceived < .seconds(1) { return }
            lastReceived = .now
            onSignal?(load.request.ticket, .received)
        case .ended:
            guard load === current else { return }
            if load.brokeOff { fail(load, .unreachable, at: load.endPosition) } else { end(load) }
        case .failed(let failure):
            fail(load, failure, at: load.position)
        }
    }

    private func end(_ load: Load) {
        let position = load.endPosition
        reset()
        switch upcoming {
        case .queued(let next, let queue):
            next.tookOver = true
            current = next
            upcoming = nil
            if queue !== player { change(to: queue) }
        case .continuing(let next, _):
            // The file is shorter than the song inside it was said to be.
            cancelPreload()
            current = makeLoad(next, at: next.start)
            fillQueue()
        case nil:
            current = nil
            isWanted = false
            player.pause()
        }
        adjustVolume()
        if isWanted { player.play() }
        let next = current
        onSignal?(load.request.ticket, .ended(at: position))
        if current === next { look() }
    }

    private func crossBoundary() {
        guard case .continuing(let next, let boundary) = upcoming, let current,
              // The observer can also fire when it is set, shortly before its time.
              current.position > next.start - 0.1
        else { return }
        player.removeTimeObserver(boundary)
        upcoming = nil
        let last = current.request
        current.request = next
        current.gain = Ramp(next.gain)
        adjustVolume()
        onSignal?(last.ticket, .ended(at: last.end ?? next.start))
        guard self.current === current, current.request.ticket == next.ticket, reported == .playing else { return }
        onSignal?(next.ticket, .playing(at: current.position))
    }

    private func fail(_ load: Load, _ failure: EngineFailure, at position: TimeInterval) {
        if load === current {
            // What was preloaded must not start by itself now.
            stop()
        } else if case .queued(let next, _) = upcoming, next === load {
            cancelPreload()
        } else {
            return
        }
        onSignal?(load.request.ticket, .failed(failure, at: position))
    }

    // MARK: - Volume

    private func adjustVolume() {
        fading?.cancel()
        fading = nil
        guard !applyVolume() else { return }
        fading = Task { [weak self, fadeTime] in
            repeat {
                try? await fadeTime.sleep(.milliseconds(20))
                guard !Task.isCancelled, let self, !self.applyVolume() else { return }
            } while true
        }
    }

    /// Returns whether volume and gain have arrived where they are going.
    private func applyVolume() -> Bool {
        let now = fadeTime.now()
        let gain = current?.gain ?? Ramp(1)
        player.volume = volume.value(at: now) * gain.value(at: now)
        return volume.isFinished(at: now) && gain.isFinished(at: now)
    }

    // MARK: - System

    private func handle(_ event: AudioSessionEvent) {
        switch event {
        case .interruptionBegan:
            yieldOutput()
            onSystemEvent?(.interruptionBegan)
        case .interruptionEnded(let shouldResume):
            onSystemEvent?(.interruptionEnded(shouldResume: shouldResume))
        case .outputLost:
            yieldOutput()
            onSystemEvent?(.outputLost)
        case .servicesReset:
            rebuild()
        }
    }

    /// The system has paused the player already. The event says so, and no `paused` follows.
    private func yieldOutput() {
        isSessionActive = false
        pause()
    }

    /// The load goes on where it was if it was playing, which is reported as a stall. Otherwise it waits for `play()`.
    private func rebuild() {
        isSessionActive = false
        var next: LoadRequest?
        switch upcoming {
        case .queued(let load, _): next = load.request
        case .continuing(let request, _): next = request
        case nil: break
        }
        cancelPreload()
        change(to: makePlayer())
        guard let current else { return }
        current.jump(to: current.isLive ? 0 : current.position)
        current.needsNewItem = true
        if isWanted {
            reportStall()
            guard current === self.current else { return }
            renewItem()
        }
        if let next { preload(next) }
    }
}

extension Load {
    fileprivate var isLive: Bool {
        if case .radio = request.source { true } else { false }
    }

    fileprivate var isTranscode: Bool {
        if case .transcode = request.source { true } else { false }
    }

    fileprivate var isFastTranscode: Bool { isTranscode && request.rate > 1 }

    /// Whether the item ended because its connection did. AVFoundation reports both alike.
    fileprivate var brokeOff: Bool {
        if isLive { return true }
        guard isTranscode, request.fileDuration > 0 else { return false }
        return position < min(request.end ?? .infinity, request.fileDuration) - 3
    }
}

extension AVURLAsset {
    fileprivate convenience init(at address: StreamAddress) {
        self.init(url: address.url, options: [AVURLAssetHTTPCookiesKey: address.cookies])
    }
}
