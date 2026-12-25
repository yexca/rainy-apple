import Foundation
import RainyModel

// MARK: - When the current entry stops by itself

extension PlayerState {
    mutating func failed(_ failure: EngineFailure, _ load: Load) {
        guard isPlaying else {
            stage = .idle
            unloadEngine()
            return
        }
        if case .file(let file) = load.source { return failed(failure, file) }
        // A station's answers say nothing about the session or the transcoder of the server.
        let isLive = queue.current?.isLive == true
        switch failure {
        case .unreachable: recover(from: .broken)
        case .unauthorized where !isLive: endSession()
        case .busy where !isLive: waitForSlot()
        case .undecodable where fallBack(from: load.source, of: queue.current): loadCurrent()
        case .missing where !isLive, .forbidden where !isLive: recover(from: .refused)
        default: skip()
        }
    }

    /// The server has nothing to do with it, and the reason may lie in the system.
    private mutating func failed(_ failure: EngineFailure, _ file: URL) {
        if failure == .unreachable { return retry(file, after: .broken) }
        giveUp(file, of: queue.current)
        loadCurrent()
    }

    private mutating func retry(_ file: URL, after cause: Recovery.Cause) {
        if !retries.take(at: position, limit: cause.retries) {
            giveUp(file, of: queue.current)
            retries = Retries()
        }
        loadCurrent()
    }

    /// From now on the server's file takes the place of the download.
    mutating func giveUp(_ file: URL, of entry: QueueEntry?) {
        guard let track = entry?.track, brokenFiles.insert(file).inserted else { return }
        emit(.reportBrokenFile(file, of: track.id))
    }

    /// From now on a transcode takes the place of the original. Returns false when there is none to change to.
    @discardableResult
    mutating func fallBack(from source: PlaybackSource, of entry: QueueEntry?) -> Bool {
        guard let track = entry?.track, !source.isTranscode else { return false }
        undecodable.insert(track.id)
        return true
    }

    private mutating func endSession() {
        leaveStage()
        unloadEngine()
        pause()
        notices.failure = PlaybackFailure(outcome: .signedOut)
    }

    private mutating func waitForSlot() {
        busyTries += 1
        guard busyTries <= 3 else { return recover(from: .refused) }
        unloadEngine()
        stage = .waitingForSlot(until: now.uptime + 5)
    }

    /// Reports the current entry and goes to the next one, or pauses.
    mutating func skip() {
        guard let entry = queue.current else { return }
        stopClock()
        failuresInARow += 1
        if failuresInARow < 3, let index = indexAfterFailure {
            notices.failure = PlaybackFailure(outcome: .skipped(entry))
            queue.moveTo(index: index)
            begin()
        } else {
            failuresInARow = 0
            leaveStage()
            unloadEngine()
            pause()
            notices.failure = PlaybackFailure(outcome: .paused(entry))
        }
    }
}

// MARK: - Asking the server

extension PlayerState {
    /// Unloads the current entry and finds out whether the server or the entry is at fault.
    mutating func recover(from cause: Recovery.Cause) {
        stopClock()
        var outage: Recovery?
        if case .loaded(let load) = stage {
            if case .file(let file) = load.source { return retry(file, after: cause) }
            outage = load.outage
        }
        leaveStage()
        unloadEngine()
        // It was downloaded in the meantime.
        if let entry = queue.current, hasFile(entry) { return loadCurrent() }
        // A break must not cost the entry that plays, so that one gets more time.
        let patience = now.uptime + (report.startedAt == nil ? 0 : 10)
        let recovery = outage ?? Recovery(cause: cause, patience: patience)
        if outage == nil, isServerAway, mayTryStation { return tryStation(after: recovery) }
        stage = .recovering(recovery)
        if replaceCurrentWhenDue() { return }
        if recovery.asksAt.map({ $0.isDue(at: now.uptime) }) ?? true { askServer() }
    }

    /// Asks now, unless a question is on its way.
    mutating func askServer() {
        if case .recovering(var recovery) = stage {
            recovery.asksAt = nil
            stage = .recovering(recovery)
        }
        guard question == nil else { return }
        questions += 1
        question = questions
        emit(.checkServer(question: questions))
    }

    mutating func cancelQuestion() {
        guard question != nil else { return }
        question = nil
        emit(.cancel(.server))
    }

    mutating func serverAnswered(_ server: ServerState, to number: Int) {
        guard number == question else { return }
        question = nil
        isServerAway = server == .unreachable
        if !isServerAway { hasToldOfSkip = false }
        guard server != .signedOut else { return endSession() }
        guard case .recovering(let recovery) = stage, let entry = queue.current else {
            if isServerAway, isPlaying, report.startedAt == nil, isCutOff { replaceCurrent() }
            return
        }
        guard server == .reachable, canPlayNow(entry) else { return keepWaiting(recovery, for: entry) }
        guard recovery.unanswered > 0 || recovery.cause == .offline else { return retry(after: recovery.cause) }
        // It was the server, not the entry.
        retries = Retries()
        busyTries = 0
        loadCurrent()
    }

    private mutating func keepWaiting(_ recovery: Recovery, for entry: QueueEntry) {
        var recovery = recovery
        recovery.asksAt = now.uptime + Recovery.delay(after: recovery.unanswered, using: &random)
        recovery.unanswered += 1
        stage = .recovering(recovery)
        guard !replaceCurrentWhenDue(), entry.isLive, hasNetwork else { return }
        // From the second question on there was a pause in between.
        if recovery.unanswered > 1 || mayTryStation { tryStation(after: recovery) }
    }

    /// Whether a station is loaded again without a pause, because a new network may be all it needs. One that breaks
    /// off after every bit of sound must not do so for ever.
    private var mayTryStation: Bool {
        mutating get {
            queue.current?.isLive == true && hasNetwork && retries.take(at: heard, limit: 3)
        }
    }

    private mutating func retry(after cause: Recovery.Cause) {
        let isLive = queue.current?.isLive == true
        // A station has no positions to compare. What was heard since the last try says the same.
        let spot = isLive ? heard : position
        if isLive, cause == .broken { return skip() }
        guard retries.take(at: spot, limit: cause.retries) else { return skip() }
        loadCurrent()
    }
}
