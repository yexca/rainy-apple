import Foundation
import RainyModel

// MARK: - What can play

extension PlayerState {
    /// Whether an entry can play as things are.
    func canPlayNow(_ entry: QueueEntry) -> Bool {
        entry.isLive ? hasNetwork : !isServerAway || hasFile(entry)
    }

    func hasFile(_ entry: QueueEntry) -> Bool { entry.track.flatMap(file) != nil }

    /// The downloaded original, unless it is no good or this device does not decode it.
    func file(of track: Track) -> URL? {
        guard let file = localFile(track.id), !brokenFiles.contains(file),
              !undecodable.contains(track.id), canPlay(track) else { return nil }
        return file
    }

    /// Whether the current entry waits for something that is away.
    var isCutOff: Bool {
        guard case .loaded(let load) = stage else { return queue.current.map { !canPlayNow($0) } ?? false }
        return switch load.source {
        case .file: false
        case .radio: !hasNetwork
        case .original, .transcode: isServerAway
        }
    }
}

// MARK: - What comes next

extension PlayerState {
    var wraps: Bool { settings.repeatMode == .all }

    /// The next entry that can play. When none can, it is the one whose turn it is, and that one waits.
    var indexAfterCurrent: Int? {
        queue.indexOfNext(wraps: wraps, where: canPlayNow) ?? queue.indexOfNext(wraps: wraps)
    }

    /// What plays when the current entry ends by itself.
    var indexAfterEnd: Int? {
        guard settings.repeatMode == .one, let current = queue.current else { return indexAfterCurrent }
        if canPlayNow(current) { return queue.currentIndex }
        return queue.indexOfNext(wraps: false, where: canPlayNow) ?? queue.currentIndex
    }

    /// The same as `indexAfterCurrent`, but an entry that failed does not follow itself.
    var indexAfterFailure: Int? {
        let failed = queue.current?.id
        return queue.indexOfNext(wraps: wraps) { $0.id != failed && canPlayNow($0) }
            ?? queue.indexOfNext(wraps: wraps) { $0.id != failed }
    }

    /// Nil when the current entry starts over instead, as the first one does.
    var indexBeforeCurrent: Int? {
        if let index = queue.indexOfPrevious(wraps: wraps, where: canPlayNow) { return index }
        if case .loaded = stage { return nil }
        guard let current = queue.current, !canPlayNow(current) else { return nil }
        return queue.indexOfPrevious(wraps: wraps)
    }

    /// Makes another entry the current one, and tells about the one whose turn it was when that is passed over.
    mutating func move(to index: Int, insteadOf turn: QueueEntry?) {
        queue.moveTo(index: index)
        guard let turn, turn.id != queue.current?.id, isPlaying, !hasToldOfSkip else { return }
        hasToldOfSkip = true
        notices.failure = PlaybackFailure(outcome: .needsConnection(turn))
    }
}

// MARK: - While the connection is away

extension PlayerState {
    mutating func networkChanged(isAvailable: Bool, isMetered: Bool) {
        hasNetwork = isAvailable
        if isAvailable { self.isMetered = isMetered }
        // Only an answer of the server ends this.
        if !isAvailable { isServerAway = true }
        // It is on its way through a network that is gone.
        cancelQuestion()
        if isAvailable, case .recovering(let recovery) = stage, queue.current?.isLive == true {
            tryStation(after: recovery)
        }
        askServer()
    }

    /// Goes on with another entry, because the current one has to wait for the connection. Returns false when there is
    /// none.
    @discardableResult
    mutating func replaceCurrent() -> Bool {
        guard let entry = queue.current else { return false }
        if hasFile(entry) {
            loadCurrent()
            return true
        }
        guard let index = replacement else { return false }
        move(to: index, insteadOf: entry)
        begin()
        return true
    }

    private var replacement: Int? {
        guard let entry = queue.current else { return nil }
        // A station fails although there is a network, and the server is away: another one would hardly do better.
        let needsFile = entry.isLive && hasNetwork
        return queue.indexOfNext(wraps: wraps) { needsFile ? hasFile($0) : canPlayNow($0) }
    }

    /// What the current entry waits for while the server does not answer.
    private var outage: Recovery? {
        guard case .recovering(let recovery) = stage, recovery.unanswered > 0 else { return nil }
        return recovery
    }

    @discardableResult
    mutating func replaceCurrentWhenDue() -> Bool {
        guard let outage, let entry = queue.current else { return false }
        return (outage.patience.isDue(at: now.uptime) || hasFile(entry)) && replaceCurrent()
    }

    /// Uptime when another entry takes the place of the current one; nil when none would.
    var replacementDeadline: TimeInterval? {
        guard let outage, !outage.patience.isDue(at: now.uptime), replacement != nil else { return nil }
        return outage.patience
    }

    /// A station does not need the server, so its own stream tells more than another question.
    mutating func tryStation(after recovery: Recovery) {
        let station = queue.current?.id
        loadWithoutBookmark()
        // One without an address is skipped.
        guard queue.current?.id == station, case .loaded(var load) = stage else { return }
        load.outage = recovery
        stage = .loaded(load)
    }
}
