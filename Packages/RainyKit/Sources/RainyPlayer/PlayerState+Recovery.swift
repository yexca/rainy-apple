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
        // A station's answers say nothing about the session or the transcoder of the server.
        let isLive = queue.current?.isLive == true
        switch failure {
        case .unreachable: recover(from: .broken)
        case .unauthorized where !isLive: endSession()
        case .busy where !isLive: waitForSlot()
        case .undecodable where fallBack(from: load.source, of: queue.current): loadCurrent()
        // The download is gone, not the track.
        case .missing where load.source.isFile && fallBack(from: load.source, of: queue.current): loadCurrent()
        case .missing where !isLive, .forbidden where !isLive: recover(from: .refused)
        default: skip()
        }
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
        let wraps = settings.repeatMode == .all && queue.entries.count > 1
        if failuresInARow < 3, queue.next(wraps: wraps) != nil {
            notices.failure = PlaybackFailure(outcome: .skipped(entry))
            _ = queue.moveToNext(wraps: wraps)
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
        leaveStage()
        unloadEngine()
        stage = .recovering(Recovery(cause: cause))
        askServer()
    }

    /// Asks now, unless a question is on its way.
    mutating func askServer() {
        guard case .recovering(var recovery) = stage, recovery.question == nil else { return }
        questions += 1
        recovery.question = questions
        recovery.asksAt = nil
        stage = .recovering(recovery)
        emit(.checkServer(question: questions))
    }

    mutating func serverAnswered(_ server: ServerState, to question: Int) {
        guard case .recovering(var recovery) = stage, recovery.question == question else { return }
        recovery.question = nil
        stage = .recovering(recovery)
        switch server {
        case .signedOut: endSession()
        case .unreachable:
            recovery.asksAt = now.uptime + Recovery.delay(after: recovery.unanswered, using: &random)
            recovery.unanswered += 1
            stage = .recovering(recovery)
        case .reachable where recovery.unanswered > 0:
            // It was the server, not the entry.
            retries = Retries()
            busyTries = 0
            loadCurrent()
        case .reachable: retry(after: recovery.cause)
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
