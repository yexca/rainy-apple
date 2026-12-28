import Foundation
import RainyModel

// MARK: - Loading the current entry

extension PlayerState {
    /// Goes to the current entry as a new play, and loads it when the listener wants sound. When it just played to its
    /// end, there is no bookmark to go on from.
    mutating func begin(at position: TimeInterval = 0, isRepetition: Bool = false) {
        startOver(at: position)
        if isRepetition { bookmark?.place() }
        if isPlaying { loadCurrent() } else { unloadEngine() }
    }

    /// Puts the current entry at `position`. Nothing of the entry or the play before carries over.
    mutating func startOver(at position: TimeInterval = 0) {
        stopClock()
        saveBookmark()
        leaveStage()
        clock.anchor = position
        clock.end = queue.current?.duration
        report = PlayReport(heardBefore: heard)
        bookmark = queue.current.flatMap { EpisodeBookmark($0, heard: heard) }
        retries = Retries()
        busyTries = 0
        failedPreload = nil
        awaitsSongs = false
        isPlaceChanged = true
        // It would never end.
        if queue.current?.isLive != false, stopTimer.sleep == .endOfEntry { stopTimer.sleep = nil }
    }

    /// Loads the current entry where it is, an episode after its bookmark was read. What has to wait for the connection
    /// gives way to another entry, at once if it was not heard yet.
    mutating func loadCurrent() {
        guard let entry = queue.current else { return }
        leaveStage()
        guard canPlayNow(entry) else {
            if report.startedAt != nil || !replaceCurrent() { recover(from: .offline) }
            return
        }
        if isServerAway { askServer() }
        guard let bookmark, bookmark.needsReading else { return loadWithoutBookmark() }
        unloadEngine()
        stage = .readingBookmark(until: now.uptime + 4)
        emit(.readBookmark(bookmark.track))
    }

    mutating func loadWithoutBookmark() {
        guard let entry = queue.current else { return }
        // The connection was lost while the bookmark was read.
        guard canPlayNow(entry) else { return loadCurrent() }
        leaveStage()
        if let bookmark, bookmark.needsReading, clock.anchor == 0, let known = episodePositions[bookmark.track] {
            clock.anchor = known
        }
        clock.anchor = entry.isLive ? 0 : entry.playable(clock.anchor)
        guard let request = request(for: entry, at: clock.anchor) else { return skip() }
        stage = .loaded(Load(request, wait: Wait(for: .start, from: now.uptime)))
        // It replaces everything, the preload too.
        forgetPreloads()
        isEngineLoaded = true
        emit(.load(request))
    }

    func bookmarkIsRead(_ track: Track.ID) -> Bool {
        if case .readingBookmark = stage { bookmark?.track == track } else { false }
    }

    mutating func bookmarkArrived(_ answer: Result<TimeInterval?, ServiceError>, of track: Track.ID) {
        guard bookmarkIsRead(track) else { return }
        if case .success(let position) = answer {
            let start = bookmark?.read(position)
            episodePositions[track] = start
            if let start { clock.anchor = start }
        }
        stage = .idle
        loadWithoutBookmark()
    }

    /// Stops waiting for whatever the current entry waits for. The engine keeps what it has.
    mutating func leaveStage() {
        switch stage {
        case .readingBookmark: emit(.cancel(.bookmark))
        case .recovering: cancelQuestion()
        default: break
        }
        stage = .idle
    }

    mutating func unloadEngine() {
        forgetPreloads()
        guard isEngineLoaded else { return }
        isEngineLoaded = false
        emit(.stop)
    }

    private mutating func forgetPreloads() {
        preload = nil
        droppedPreloads = []
    }

    /// Nil for a station without a usable address. `position` is an entry time.
    private mutating func request(for entry: QueueEntry, at position: TimeInterval) -> LoadRequest? {
        guard let source = source(for: entry, at: position, isMetered: isMetered) else { return nil }
        tickets += 1
        let fileDuration = entry.track?.duration ?? 0
        return LoadRequest(
            ticket: LoadTicket(number: tickets),
            source: source,
            start: entry.fileTime(position),
            end: entry.segment.map(\.end).flatMap { fileDuration > 0 && $0 >= fileDuration ? nil : $0 },
            fileDuration: fileDuration,
            gain: gain(for: entry),
            rate: rate(for: entry)
        )
    }

    /// What the server makes of the current entry's file: as it is loaded, or as it would be.
    var conversion: Transcode? {
        let source = if case .loaded(let load) = stage {
            load.source
        } else {
            queue.current.flatMap { source(for: $0, at: clock.anchor, isMetered: isMetered) }
        }
        guard case .transcode(_, let conversion, _) = source else { return nil }
        return conversion
    }

    private func source(
        for entry: QueueEntry, at position: TimeInterval, isMetered: Bool, fromServer: Bool = false
    ) -> PlaybackSource? {
        if case .station(let station) = entry.content { return URL(string: station.streamUrl).map { .radio($0) } }
        guard let track = entry.track else { return nil }
        let plan = StreamPlan(
            quality: isMetered ? settings.meteredQuality : settings.quality,
            format: settings.transcodeFormat,
            localFile: fromServer ? nil : file(of: track),
            isPlayable: !undecodable.contains(track.id) && canPlay(track)
        )
        return plan.source(for: track, from: entry.fileTime(position))
    }
}

extension PlayerState.Load {
    init(_ request: LoadRequest, wait: PlayerState.Wait? = nil) {
        self.init(
            ticket: request.ticket, source: request.source, gain: request.gain, rate: request.rate, wait: wait
        )
    }
}

// MARK: - Preloading the next one

extension PlayerState {
    /// What plays when the current entry ends by itself.
    var following: QueueEntry? {
        guard stopTimer.sleep != .endOfEntry else { return nil }
        return indexAfterEnd.map { queue.entries[$0] }
    }

    /// Nothing can be buffered for a live stream, and an episode starts at its bookmark, which is read first.
    private var preloadable: QueueEntry? {
        guard settings.preloadsNext, queue.current?.isLive == false, let next = following,
              !next.isLive, !next.isEpisode else { return nil }
        return next
    }

    /// Where in the current entry the next one is preloaded, 20 seconds before its turn; nil when it is or cannot be.
    var preloadPosition: TimeInterval? {
        guard preload == nil, let end = clock.end, let next = preloadable, next.id != failedPreload, canPlayNow(next)
        else { return nil }
        return end - 20 * clock.rate
    }

    mutating func updatePreload() {
        if let ready = preload, !isStillNext(ready) {
            preload = nil
            droppedPreloads.insert(ready.load.ticket)
            emit(.cancelPreload)
        }
        guard clock.isRunning, let due = preloadPosition, due.isDue(at: position), let next = preloadable,
              let request = request(for: next, at: 0) else { return }
        preload = Preload(entry: next.id, isMetered: isMetered, load: Load(request))
        emit(.preload(request))
    }

    private func isStillNext(_ ready: Preload) -> Bool {
        guard let next = preloadable, next.id == ready.entry else { return false }
        // Neither a download that is complete by now nor another network is a reason to start over right before the
        // entry plays.
        let source = source(
            for: next, at: 0, isMetered: ready.isMetered, fromServer: !ready.load.source.isFile
        )
        return source == ready.load.source
    }
}

// MARK: - What the engine reports

extension PlayerState {
    mutating func receive(_ signal: EngineSignal, for ticket: LoadTicket) {
        if case .loaded(let load) = stage, load.ticket == ticket {
            receive(signal, for: load)
        } else if let ready = preload, ready.load.ticket == ticket {
            guard case .failed(let failure, _) = signal else { return }
            let entry = queue.entries.first { $0.id == ready.entry }
            if case .file(let file) = ready.load.source {
                if failure != .unreachable { giveUp(file, of: entry) }
            } else if failure == .undecodable {
                fallBack(from: ready.load.source, of: entry)
            }
            failedPreload = ready.entry
            preload = nil
        } else if case .playing = signal, droppedPreloads.contains(ticket), case .loaded = stage, isPlaying {
            // The engine had moved on to this one before it was told to forget it.
            loadCurrent()
        }
    }

    private mutating func receive(_ signal: EngineSignal, for load: Load) {
        guard let entry = queue.current else { return }
        // Before the first sound, and after a jump until it is done, the engine's position is not where the entry is.
        func place(_ time: TimeInterval) -> TimeInterval {
            clock.isRunning && time.isFinite ? entry.entryTime(time) : position
        }
        switch signal {
        case .playing(let time): soundStarted(at: time.isFinite ? entry.entryTime(time) : position)
        case .stalled(let time):
            guard clock.isRunning else { return }
            stopClock(at: place(time))
            wait(for: .stall)
        case .received:
            guard let reason = load.wait?.reason else { return }
            wait(for: reason)
        case .paused(let time):
            guard isPlaying else { return }
            stopClock(at: place(time))
            pause()
            unexplainedPauseAt = now.uptime
        case .ended: ended(load)
        case .failed(let failure, let time):
            stopClock(at: place(time))
            failed(failure, load)
        }
    }

    mutating func wait(for reason: Wait.Reason) {
        guard case .loaded(var load) = stage else { return }
        load.wait = Wait(for: reason, from: now.uptime)
        stage = .loaded(load)
    }

    private mutating func soundStarted(at position: TimeInterval) {
        // It started before the engine heard of the pause.
        guard isPlaying, case .loaded(var load) = stage else { return emit(.pause) }
        load.wait = nil
        load.hasSound = true
        load.outage = nil
        stage = .loaded(load)
        startClock(at: position)
        droppedPreloads = []
        failuresInARow = 0
        busyTries = 0
        bookmark?.play()
        if report.startedAt == nil {
            report.startedAt = now.date
            if let track = queue.current?.reportedTrack { emit(.reportNowPlaying(track.id)) }
        }
    }

    private mutating func ended(_ load: Load) {
        // The listener jumped back while the entry was ending, so the engine moved within the wrong one.
        if load.wait?.reason == .seek { return loadCurrent() }
        // An empty file. It counts as a failure, or it would repeat as fast as the engine can load it.
        guard load.hasSound else { return failed(.undecodable, load) }

        stopClock(at: queue.current?.duration)
        if let removal = bookmark?.finish(), let track = bookmark?.track {
            episodePositions[track] = removal
            emit(.saveBookmark(removal, for: track))
        }
        bookmark = nil
        let stops = stopTimer.sleep == .endOfEntry
        if stops {
            stopTimer.expire(.sleep)
            if isPlaying { notices.stop = .sleep }
        }
        // Set aside before the queue moves, because it is what plays now.
        let ready = preload
        guard let index = indexAfterEnd else { return finishQueue(awaitingSongs: !stops) }
        if stops { isPlaying = false }
        let repeats = settings.repeatMode == .one
        let isRepetition = repeats && index == queue.currentIndex
        move(to: index, insteadOf: repeats ? queue.current : queue.next(wraps: wraps))
        if isPlaying, let ready, ready.entry == queue.current?.id {
            startOver()
            stage = .loaded(ready.load)
            wait(for: .start)
            preload = nil
            if isServerAway { askServer() }
        } else {
            begin(isRepetition: isRepetition)
        }
    }

    /// Stops on the last entry, at its start.
    mutating func finishQueue(awaitingSongs: Bool) {
        let isSearching = settings.isInfinite && search.running != nil
        let wasPlaying = isPlaying
        isPlaying = false
        begin()
        awaitsSongs = awaitingSongs && isSearching && wasPlaying
    }
}
