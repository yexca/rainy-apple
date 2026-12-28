import Foundation
import RainyModel

/// The player as a value: an event changes it and returns what is to be done. The rules are in `docs/playback.md`.
///
/// Every event ends in `settle()`, which compares what should be with what is: which song is preloaded, how loud it
/// plays, what the lock screen shows, what the server knows. A command therefore only changes what it is about.
@MainActor
struct PlayerState {
    // MARK: The listener's side

    var queue = PlayQueue()
    var settings: PlayerSettings
    /// Whether the listener wants sound. What becomes of it is the `stage`.
    var isPlaying = false
    var clock = PlaybackClock()
    var stopTimer = StopTimer()
    var notices = PlayerNotices()

    // MARK: The current entry

    var stage = Stage.idle
    var report = PlayReport(heardBefore: 0)
    var bookmark: EpisodeBookmark?
    var retries = Retries()
    var busyTries = 0

    // MARK: The engine

    var tickets = 0
    /// Whether the engine holds anything, also a preload alone.
    var isEngineLoaded = false
    var preload: Preload?
    /// The entry whose preload failed.
    var failedPreload: QueueEntry.ID?
    /// Preloads the engine was told to forget. It may have moved on to one before it heard that.
    var droppedPreloads: Set<LoadTicket> = []
    /// Tracks whose original turned out not to be decodable here.
    var undecodable: Set<Track.ID> = []
    var volume: Float?
    var fade: Fade?

    // MARK: The connection

    /// What the system says. A station needs no more than this.
    var hasNetwork = true
    /// Data may cost in this network, or in the last one while there is none.
    var isMetered = false
    /// The server did not answer the last question, or there was no network since then.
    var isServerAway = false
    /// The number of the question on its way.
    var question: Int?
    var questions = 0
    /// Downloads that turned out to be no good.
    var brokenFiles: Set<URL> = []
    /// Where episodes were left, for when the server cannot tell.
    var episodePositions: [Track.ID: TimeInterval] = [:]
    /// The listener knows that entries are passed over, and the server has not answered since.
    var hasToldOfSkip = false

    // MARK: Everything else that outlives an entry

    /// Skips since the last sound.
    var failuresInARow = 0
    var resumesAfterInterruption = false
    /// Uptime of a pause nobody asked for. The reason may arrive right after it.
    var unexplainedPauseAt: TimeInterval?
    /// The queue ended while more songs were on their way.
    var awaitsSongs = false
    var search = SongSearch()
    var loudness = LoudnessLookup()
    var leftOut: LeftOutList?
    var offeredQueue: ServerQueueContent?
    var sync = QueueSync()
    var synced = QueuePoint()
    /// The listener has done nothing yet with a queue that was restored.
    var isUntouched = false
    var archivedRevision = 0
    var archivedMarks: [QueueMark] = []
    var isPlaceChanged = false
    var placeSavedAt: TimeInterval = 0
    var shown: (info: NowPlayingInfo, at: TimeInterval)?
    /// Nothing happens any more.
    var isClosed = false

    /// Like `heard`, until the clock started last.
    private var heardBefore: TimeInterval = 0
    private(set) var now = Moment(uptime: 0, date: .distantPast)
    private var effects: [PlayerEffect] = []

    let canPlay: @MainActor (Track) -> Bool
    let localFile: @MainActor (Track.ID) -> URL?
    var random: SeededGenerator

    init(
        settings: PlayerSettings,
        canPlay: @escaping @MainActor (Track) -> Bool,
        localFile: @escaping @MainActor (Track.ID) -> URL?,
        seed: UInt64 = .random(in: 0 ... .max)
    ) {
        self.settings = settings
        self.canPlay = canPlay
        self.localFile = localFile
        random = SeededGenerator(state: seed)
    }

    mutating func handle(_ event: PlayerEvent, at moment: Moment) -> [PlayerEffect] {
        guard !isClosed else { return [] }
        now = moment
        // First, because a timer that ran out while the app slept must not stop what the listener starts now.
        runStopTimer()
        react(to: event)
        if !isClosed { settle() }
        defer { effects = [] }
        return effects
    }

    mutating func emit(_ effect: PlayerEffect) { effects.append(effect) }
}

// MARK: - Types

extension PlayerState {
    /// How far the current entry is on its way to the loudspeaker. While paused it is `idle` or `loaded`.
    enum Stage: Equatable {
        /// Playing loads the entry where it is.
        case idle
        case readingBookmark(until: TimeInterval)
        case loaded(Load)
        /// The server transcodes as much as it can.
        case waitingForSlot(until: TimeInterval)
        case recovering(Recovery)
    }

    struct Load: Equatable {
        let ticket: LoadTicket
        let source: PlaybackSource
        var gain: Float
        var rate: Double
        var hasSound = false
        /// Set while there should be sound but is none.
        var wait: Wait?
        /// Set when a station is tried again although the server is away: what it was waiting for until then.
        var outage: Recovery?
    }

    struct Wait: Equatable {
        enum Reason { case start, seek, stall }

        let reason: Reason
        /// Uptime after which the server is asked.
        var until: TimeInterval

        init(for reason: Reason, from now: TimeInterval) {
            self.reason = reason
            until = now + (reason == .stall ? 3 : 15)
        }
    }

    struct Preload: Equatable {
        let entry: QueueEntry.ID
        /// Whether its source was chosen for a metered network.
        let isMetered: Bool
        var load: Load
    }

    /// The engine lowers the volume to nothing until `end`.
    struct Fade: Equatable {
        let volume: Float
        let end: TimeInterval
    }

    /// What of the queue the server knows about.
    struct QueuePoint: Equatable {
        var revision = 0
        var current: QueueEntry.ID?
    }

    var phase: PlaybackPhase {
        guard queue.current != nil else { return .empty }
        guard isPlaying else { return .paused }
        if clock.isRunning { return .playing }
        if case .recovering(let recovery) = stage, recovery.unanswered > 0 || recovery.cause == .offline {
            return .reconnecting
        }
        return .loading
    }
}

public enum PlaybackPhase: Equatable, Sendable {
    /// Nothing is queued.
    case empty
    case paused
    /// Sound is on its way, for the first time or again.
    case loading
    case playing
    /// The server does not answer. Playback goes on when it does.
    case reconnecting
}

/// SplitMix64. Its numbers follow from the seed, which makes a test with random numbers repeatable.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var value = state
        value = (value ^ (value >> 30)) &* 0xbf58_476d_1ce4_e5b9
        value = (value ^ (value >> 27)) &* 0x94d0_49bb_1331_11eb
        return value ^ (value >> 31)
    }
}

// MARK: - The clock

extension PlayerState {
    var position: TimeInterval { clock.position(at: now) }

    /// Seconds of recordings that were heard since the player was made, at any speed. What depends on listening
    /// compares two of these.
    var heard: TimeInterval { heardBefore + clock.elapsed(at: now) }

    mutating func startClock(at position: TimeInterval) {
        stopClock(at: position)
        clock.runningSince = now.uptime
    }

    mutating func stopClock(at position: TimeInterval? = nil) {
        let position = position ?? self.position
        heardBefore = heard
        clock.runningSince = nil
        clock.anchor = position
    }

    private func uptime(whenHeard seconds: TimeInterval) -> TimeInterval? {
        clock.isRunning ? now.uptime + (seconds - heard) / clock.rate : nil
    }

    /// An episode plays as fast as the listener wants, everything else as it is.
    func rate(for entry: QueueEntry?) -> Double { entry?.isEpisode == true ? settings.episodeSpeed : 1 }

    private mutating func updateRate() {
        let rate = rate(for: queue.current)
        if rate != clock.rate {
            let isRunning = clock.isRunning
            stopClock()
            clock.rate = rate
            if isRunning { startClock(at: clock.anchor) }
        }
        guard case .loaded(var load) = stage, load.rate != rate else { return }
        load.rate = rate
        stage = .loaded(load)
        emit(.setRate(rate, for: load.ticket))
    }

    private func uptime(whenAt position: TimeInterval) -> TimeInterval? {
        clock.isRunning ? now.uptime + (position - self.position) / clock.rate : nil
    }
}

// MARK: - After every event

extension PlayerState {
    private mutating func settle() {
        updateRate()
        runStage()
        submitPlay()
        if let bookmark, (bookmark.savedAt + EpisodeBookmark.interval).isDue(at: heard) { saveBookmark() }
        findSongs()
        updatePreload()
        updateLoudness()
        updateGain()
        updateVolume()
        updateControls()
        updateServerQueue()
        updateArchive()
    }

    /// Seconds until time alone makes a difference; nil when it does not.
    var secondsUntilNextStep: TimeInterval? {
        guard !isClosed else { return nil }
        let deadlines = [
            stageDeadline,
            replacementDeadline,
            report.isSubmitted ? nil : reportedTrack.flatMap {
                uptime(whenHeard: report.heardBefore + PlayReport.threshold(for: $0))
            },
            bookmark.flatMap { uptime(whenHeard: $0.savedAt + EpisodeBookmark.interval) },
            preloadPosition.flatMap(uptime(whenAt:)),
            loudness.busyUntil,
            stopTimer.deadline.map { now.uptime + $0.timeIntervalSince(now.date) },
            fadeStart,
            sync.isEnabled ? sync.dueAt ?? uptime(whenHeard: sync.savedAt + QueueSync.interval) : nil,
            uptime(whenHeard: placeSavedAt + Self.placeInterval),
        ]
        return deadlines.compactMap(\.self).min().map { max(0, $0 - now.uptime) }
    }

    private var stageDeadline: TimeInterval? {
        switch stage {
        case .idle: nil
        case .readingBookmark(let until), .waitingForSlot(let until): until
        case .loaded(let load): load.wait?.until
        case .recovering(let recovery): recovery.asksAt
        }
    }

    private mutating func runStage() {
        replaceCurrentWhenDue()
        guard let deadline = stageDeadline, deadline.isDue(at: now.uptime) else { return }
        switch stage {
        case .idle: break
        case .readingBookmark: loadWithoutBookmark()
        case .waitingForSlot: loadCurrent()
        case .loaded: recover(from: .silent)
        case .recovering: askServer()
        }
    }

    private mutating func submitPlay() {
        guard !report.isSubmitted, let startedAt = report.startedAt, let track = reportedTrack,
              (report.heardBefore + PlayReport.threshold(for: track)).isDue(at: heard) else { return }
        report.isSubmitted = true
        emit(.submitPlay(track.id, startedAt: startedAt))
    }

    private var reportedTrack: Track? { queue.current?.reportedTrack }

    private mutating func findSongs() {
        // Suggestions would change a restored queue, which then replaced the server's.
        guard settings.isInfinite, settings.repeatMode == .off, !isUntouched, !isServerAway,
              let request = search.next(for: queue) else { return }
        emit(.findSongs(request))
    }

    mutating func cancelSearch() {
        if search.reset() { emit(.cancel(.songs)) }
        awaitsSongs = false
    }
}

// MARK: - Loudness and volume

extension PlayerState {
    private mutating func updateLoudness() {
        let wanted = settings.replayGain == .off ? [] : [queue.current, following]
            .compactMap { $0?.track }
            .filter { !$0.hasReplayGain }
            .map(\.id)
        for step in loudness.update(wanted: wanted, isPlaying: isPlaying, now: now.uptime) {
            switch step {
            case .measure(let track): emit(.measureLoudness(track))
            case .cancel: emit(.cancel(.loudness))
            }
        }
    }

    func gain(for entry: QueueEntry) -> Float {
        guard let track = entry.track else { return 1 }
        return ReplayGain.gain(for: track, mode: settings.replayGain, measured: loudness.known[track.id])
    }

    private mutating func updateGain() {
        if case .loaded(var load) = stage, let entry = queue.current, updateGain(of: &load, for: entry) {
            stage = .loaded(load)
        }
        if var ready = preload, let entry = following, updateGain(of: &ready.load, for: entry) { preload = ready }
    }

    private mutating func updateGain(of load: inout Load, for entry: QueueEntry) -> Bool {
        let gain = gain(for: entry)
        guard gain != load.gain else { return false }
        load.gain = gain
        emit(.setGain(gain, for: load.ticket, over: 0.4))
        return true
    }

    private mutating func updateVolume() {
        // Squared: the ear hears loudness in ratios, not in steps.
        let volume = settings.isMuted ? 0 : Float(settings.volume * settings.volume)
        if isPlaying, let left = secondsUntilStop, (left - StopTimer.fade).isDue(at: 0) {
            let end = now.uptime + left
            if let fade, fade.volume == volume, abs(fade.end - end) < 0.25 { return }
            fade = Fade(volume: volume, end: end)
            emit(.setVolume(volume * Float(max(0, left) / StopTimer.fade), over: 0))
            emit(.setVolume(0, over: max(0, left)))
        } else if fade != nil || volume != self.volume {
            // Coming back in the middle of a fade must not be a jump.
            emit(.setVolume(volume, over: fade != nil && isPlaying ? 0.4 : 0))
            fade = nil
        }
        self.volume = volume
    }

    /// Until a timer stops playback.
    private var secondsUntilStop: TimeInterval? {
        let deadline = stopTimer.deadline?.timeIntervalSince(now.date)
        guard stopTimer.sleep == .endOfEntry, clock.isRunning, let duration = clock.end else { return deadline }
        return min(deadline ?? .infinity, (duration - position) / clock.rate)
    }

    private var fadeStart: TimeInterval? {
        guard isPlaying, fade == nil, let left = secondsUntilStop else { return nil }
        return now.uptime + left - StopTimer.fade
    }
}

// MARK: - The lock screen

extension PlayerState {
    private mutating func updateControls() {
        guard let entry = queue.current else {
            if shown != nil { emit(.show(nil)) }
            shown = nil
            return
        }
        let info = NowPlayingInfo(entry: entry, position: position, rate: clock.rate, isPlaying: clock.isRunning)
        if let shown {
            // The system runs the clock itself, so only a jump is news.
            var expected = shown.info
            if expected.isPlaying { expected.position += (now.uptime - shown.at) * expected.rate }
            if abs(expected.position - info.position) < 0.5 { expected.position = info.position }
            guard expected != info else { return }
        }
        shown = (info, now.uptime)
        emit(.show(info))
    }
}

// MARK: - What is kept

extension PlayerState {
    private static let placeInterval: TimeInterval = 5

    func serverQueueUpdate() -> ServerQueueUpdate? { ServerQueueUpdate(queue, position: position) }

    private mutating func updateServerQueue() {
        let point = QueuePoint(revision: queue.revision, current: queue.current?.id)
        if point != synced {
            synced = point
            sync.change(at: now.uptime)
        }
        sync.progress(heard: heard, at: now.uptime)
        if let update = sync.next(serverQueueUpdate, heard: heard, at: now.uptime) { emit(.saveServerQueue(update)) }
    }

    mutating func updateArchive() {
        guard let current = queue.current else {
            if archivedRevision != queue.revision { emit(.clearArchive) }
            archivedRevision = queue.revision
            return
        }
        if archivedRevision != queue.revision {
            archivedRevision = queue.revision
            emit(.archive(ArchivedQueue(entries: queue.entries, originalOrder: queue.originalOrder)))
        }
        guard isPlaceChanged || sync.marks != archivedMarks || (placeSavedAt + Self.placeInterval).isDue(at: heard)
        else { return }
        isPlaceChanged = false
        placeSavedAt = heard
        archivedMarks = sync.marks
        emit(.archivePlace(ArchivedPlace(
            entry: current.id, position: current.isLive ? 0 : position, serverMarks: sync.marks
        )))
    }

    mutating func saveBookmark() {
        guard var bookmark else { return }
        if let position = bookmark.save(position, heard: heard) {
            episodePositions[bookmark.track] = position
            emit(.saveBookmark(position, for: bookmark.track))
        }
        self.bookmark = bookmark
    }
}
