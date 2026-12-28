import Foundation
import RainyModel

extension PlayerState {
    mutating func react(to event: PlayerEvent) {
        if event.isCommand {
            isUntouched = false
            noteActivity()
        }
        switch event {
        case .playList(let entries, let start, let shuffled): playList(entries, startingAt: start, shuffled: shuffled)
        case .playNext(let entries): add(entries) { $0.insertNext($1) }
        case .addToQueue(let entries): add(entries) { $0.append($1) }
        case .play: playAsListener()
        case .pause: pauseAsListener()
        case .togglePlayPause: isPlaying ? pauseAsListener() : playAsListener()
        case .next: next()
        case .previous: previous()
        case .jump(let id): jump(to: id)
        case .seek(let position): seek(to: position)
        case .skip(let seconds): skip(by: seconds)
        case .remove(let ids): remove(ids)
        case .move(let ids, let target): queue.move(ids, before: target)
        case .clearQueue: if queue.current != nil { clearQueue() }
        case .clearUpcoming: queue.removeUpcoming()
        case .setShuffled(let isOn): isOn ? queue.shuffle(using: &random) : queue.unshuffle()
        case .setSleep(let sleep): setSleep(sleep)
        case .sleep(let minutes): stopTimer.sleep(minutes: minutes, from: now.date)
        case .extendSleep(let minutes): stopTimer.extendSleep(minutes: minutes, from: now.date)
        case .putBackLeftOutSongs: putBackLeftOutSongs()
        case .takeServerQueue: takeServerQueue()
        case .activity: noteActivity()
        case .remote(let command): obey(command)
        case .dismiss(let kind): dismiss(kind)
        case .change(let settings): change(settings)
        case .update(let tracks): update(tracks)

        case .signal(let ticket, let signal): receive(signal, for: ticket)
        case .system(let event): receive(event)
        case .networkChanged(let isAvailable, let isMetered):
            networkChanged(isAvailable: isAvailable, isMetered: isMetered)
        case .connectionMayBeBack: askServer()
        case .enteredBackground: saveEverything()
        case .timePassed: break
        case .close(let forgetsQueue): close(forgetsQueue: forgetsQueue)

        case .deviceQueue(let archived): restore(archived)
        case .serverQueue(let content): receive(content)
        case .serverState(let server, let question): serverAnswered(server, to: question)
        case .bookmark(let answer, let track): bookmarkArrived(answer, of: track)
        case .bookmarkNotSaved(let track): if bookmark?.track == track { bookmark?.saveFailed() }
        case .songs(let tracks, let request): songsArrived(tracks ?? [], for: request)
        case .loudness(let result, let track): loudness.finish(track, with: result, now: now.uptime)
        case .serverQueueSaved(let success):
            if let next = sync.finish(success: success, next: serverQueueUpdate) { emit(.saveServerQueue(next)) }
        }
    }
}

extension PlayerEvent {
    /// Whether the listener did it.
    fileprivate var isCommand: Bool {
        switch self {
        case .playList, .playNext, .addToQueue, .play, .pause, .togglePlayPause, .next, .previous, .jump, .seek,
             .skip, .remove, .move, .clearQueue, .clearUpcoming, .setShuffled, .setSleep, .sleep, .extendSleep,
             .putBackLeftOutSongs, .takeServerQueue, .remote, .change: true
        default: false
        }
    }
}

// MARK: - Playing

extension PlayerState {
    private mutating func playAsListener() {
        resumesAfterInterruption = false
        unexplainedPauseAt = nil
        play()
    }

    private mutating func pauseAsListener() {
        resumesAfterInterruption = false
        unexplainedPauseAt = nil
        awaitsSongs = false
        pause()
    }

    private mutating func play() {
        guard !isPlaying, queue.current != nil else { return }
        isPlaying = true
        awaitsSongs = false
        notices.failure = nil
        notices.stop = nil
        sync.change(at: now.uptime)
        if case .loaded = stage {
            wait(for: .start)
            emit(.play)
        } else if let entry = queue.current, !canPlayNow(entry) {
            // The last answer may be from long ago. The listener wants this entry, so the server is asked first.
            recover(from: .offline)
        } else {
            loadCurrent()
        }
    }

    /// Stops the sound where it is.
    mutating func pause() {
        guard isPlaying else { return }
        isPlaying = false
        stopClock()
        retries = Retries()
        busyTries = 0
        if case .loaded(var load) = stage, queue.current?.isLive == false {
            load.wait = nil
            stage = .loaded(load)
            emit(.pause)
        } else {
            leaveStage()
            unloadEngine()
        }
        if queue.current?.isLive == true { clock.anchor = 0 }
        saveBookmark()
        sync.change(at: now.uptime)
        isPlaceChanged = true
    }

    private mutating func seek(to time: TimeInterval) {
        guard let entry = queue.current, !entry.isLive, time.isFinite else { return }
        awaitsSongs = false
        stopClock(at: entry.playable(time))
        bookmark?.place()
        switch stage {
        case .loaded:
            if isPlaying { wait(for: .seek) }
            emit(.seek(to: entry.fileTime(position)))
        case .readingBookmark: loadCurrent()
        case .idle, .waitingForSlot, .recovering: break
        }
        saveBookmark()
        sync.change(at: now.uptime, sought: true)
        isPlaceChanged = true
    }

    /// Whether it is known where the entry is. An episode may go on from a bookmark that has yet to be read, and
    /// whoever skips from its start would lose it.
    var canSkip: Bool {
        guard let entry = queue.current, !entry.isLive else { return false }
        return bookmark?.needsReading != true || clock.anchor > 0
    }

    private mutating func skip(by seconds: TimeInterval) {
        if canSkip { seek(to: position + seconds) }
    }

    private mutating func next() {
        guard queue.current != nil else { return }
        guard let index = indexAfterCurrent else { return finishQueue(awaitingSongs: true) }
        move(to: index, insteadOf: queue.next(wraps: wraps))
        begin()
    }

    private mutating func previous() {
        guard let current = queue.current else { return }
        // A live stream has no start to go back to.
        if !current.isLive, position > 3 { return seek(to: 0) }
        guard let index = indexBeforeCurrent else { return seek(to: 0) }
        move(to: index, insteadOf: queue.indexOfPrevious(wraps: wraps).map { queue.entries[$0] })
        begin()
    }

    private mutating func jump(to id: QueueEntry.ID) {
        resumesAfterInterruption = false
        guard id != queue.current?.id else { return play() }
        guard queue.moveTo(id) else { return }
        startPlaying()
    }

    /// Plays the current entry from its start.
    private mutating func startPlaying() {
        resumesAfterInterruption = false
        isPlaying = true
        notices.failure = nil
        notices.stop = nil
        begin()
    }

    private mutating func obey(_ command: RemoteCommand) {
        switch command {
        case .play: playAsListener()
        case .pause: pauseAsListener()
        case .togglePlayPause: isPlaying ? pauseAsListener() : playAsListener()
        case .stop:
            pauseAsListener()
            seek(to: 0)
        case .next: next()
        case .previous: previous()
        case .seek(let position): seek(to: position)
        case .skip(let seconds): skip(by: seconds)
        }
    }
}

// MARK: - The queue

extension PlayerState {
    private mutating func playList(_ all: [QueueEntry], startingAt start: Int?, shuffled: Bool?) {
        guard !all.isEmpty else { return }
        dismiss(.leftOut)
        let (entries, picked) = leavingOut(distinct(all), picked: start?.clamped(to: 0...(all.count - 1)))
        cancelSearch()
        queue.replace(
            with: entries, startingAt: picked, shuffled: shuffled ?? queue.isShuffled, using: &random
        )
        startPlaying()
    }

    private mutating func add(_ all: [QueueEntry], insert: (inout PlayQueue, [QueueEntry]) -> Void) {
        guard !all.isEmpty else { return }
        let (entries, _) = leavingOut(distinct(all, from: queue.entries), picked: nil)
        if queue.current != nil { return insert(&queue, entries) }
        queue.replace(with: entries, startingAt: 0, shuffled: queue.isShuffled, using: &random)
        startPlaying()
    }

    /// Entries are told apart by their ids, so one that is there already comes in as a new one.
    private func distinct(_ new: [QueueEntry], from queued: [QueueEntry] = []) -> [QueueEntry] {
        var seen = Set(queued.lazy.map(\.id))
        return new.map { seen.insert($0.id).inserted ? $0 : QueueEntry($0.content) }
    }

    /// Applies the skip settings and remembers what they left out.
    private mutating func leavingOut(_ all: [QueueEntry], picked: Int?) -> ([QueueEntry], Int?) {
        let result = SkipRules(settings).apply(to: all, picked: picked)
        if let songs = result.leftOut {
            leftOut = songs
            notices.leftOut = songs.notice
        }
        return (result.entries, result.picked)
    }

    private mutating func putBackLeftOutSongs() {
        if let leftOut { queue.putBack(leftOut) }
        dismiss(.leftOut)
    }

    private mutating func remove(_ ids: Set<QueueEntry.ID>) {
        let current = queue.current?.id
        queue.remove(ids)
        guard queue.current != nil else { return clearQueue() }
        if queue.current?.id != current { begin() }
    }

    private mutating func clearQueue() {
        cancelSearch()
        queue.clear()
        isPlaying = false
        begin()
    }

    private mutating func update(_ tracks: [Track]) {
        queue.update(Dictionary(tracks.map { ($0.id, $0) }) { _, last in last })
        clock.end = queue.current?.duration
    }

    private mutating func songsArrived(_ tracks: [Track], for request: Int) {
        guard search.finish(request) else { return }
        let songs = queue.suggestions(from: tracks, rules: SkipRules(settings))
        let continues = awaitsSongs && !songs.isEmpty
        awaitsSongs = false
        guard !songs.isEmpty else { return }
        queue.appendSuggestions(songs)
        guard continues, queue.moveTo(songs[0].id) else { return }
        isPlaying = true
        begin()
    }

    private mutating func dismiss(_ kind: PlayerNotices.Kind) {
        switch kind {
        case .leftOut:
            leftOut = nil
            notices.leftOut = nil
        case .failure: notices.failure = nil
        case .stop: notices.stop = nil
        case .serverQueue:
            offeredQueue = nil
            notices.serverQueue = nil
        }
    }
}

// MARK: - Settings and timers

extension PlayerState {
    private mutating func change(_ new: PlayerSettings) {
        let old = settings
        settings = new
        if old.isInfinite, !new.isInfinite {
            cancelSearch()
            queue.removeUpcoming { $0.isSuggestion }
        }
        if (old.stopsWhenAway, old.awayMinutes) != (new.stopsWhenAway, new.awayMinutes) {
            stopTimer.awayAt = nil
            noteActivity()
        }
    }

    private mutating func noteActivity() {
        guard settings.stopsWhenAway else { return }
        stopTimer.noteActivity(awayAfter: settings.awayMinutes, at: now.date)
    }

    private mutating func setSleep(_ sleep: StopTimer.Sleep?) {
        // A live stream does not end, and neither does nothing.
        if sleep == .endOfEntry, queue.current?.isLive != false { return }
        stopTimer.sleep = sleep
    }

    mutating func runStopTimer() {
        guard let part = stopTimer.due(at: now.date) else { return }
        stopTimer.expire(part)
        resumesAfterInterruption = false
        awaitsSongs = false
        guard isPlaying else { return }
        pause()
        notices.stop = part
    }
}

// MARK: - The system

extension PlayerState {
    private mutating func receive(_ event: SystemAudioEvent) {
        switch event {
        case .interruptionBegan:
            awaitsSongs = false
            // The engine may have reported the pause before the system said why.
            let wasPlaying = isPlaying || unexplainedPauseAt.map { now.uptime - $0 < 1 } ?? false
            unexplainedPauseAt = nil
            pause()
            if wasPlaying { resumesAfterInterruption = true }
        case .interruptionEnded(let shouldResume):
            let resumes = resumesAfterInterruption && shouldResume
            resumesAfterInterruption = false
            if resumes { play() }
        case .outputLost:
            awaitsSongs = false
            resumesAfterInterruption = false
            pause()
        }
    }

    private mutating func saveEverything() {
        saveBookmark()
        if isPlaying { sync.change(at: now.uptime) }
        sync.flush(at: now.uptime)
        isPlaceChanged = true
    }

    private mutating func close(forgetsQueue: Bool) {
        pause()
        saveBookmark()
        if let update = sync.last(serverQueueUpdate) { emit(.saveServerQueue(update)) }
        if forgetsQueue {
            emit(.clearArchive)
        } else {
            isPlaceChanged = true
            updateArchive()
        }
        cancelSearch()
        leaveStage()
        cancelQuestion()
        unloadEngine()
        emit(.cancel(.loudness))
        emit(.show(nil))
        queue = PlayQueue()
        clock = PlaybackClock()
        stopTimer = StopTimer()
        notices = PlayerNotices()
        isClosed = true
    }
}

// MARK: - The queue from last time

extension PlayerState {
    /// Paused, where it was.
    private mutating func restore(_ saved: RestoredQueue) {
        cancelSearch()
        resumesAfterInterruption = false
        pause()
        queue.restore(saved)
        begin(at: saved.position)
        sync.adopt(serverQueueUpdate())
        synced = QueuePoint(revision: queue.revision, current: queue.current?.id)
        isUntouched = true
    }

    private mutating func restore(_ archived: ArchivedQueue?) {
        guard let archived else { return }
        sync.marks = archived.place?.serverMarks ?? []
        guard queue.revision == 0, let saved = RestoredQueue(archived) else { return }
        restore(saved)
        archivedRevision = queue.revision
    }

    private mutating func receive(_ content: ServerQueueContent?) {
        sync.isEnabled = true
        guard let content, let saved = restored(content) else { return }
        let mark = QueueMark(content.queue)
        if queue.revision == 0 {
            sync.marks = [mark]
            return restore(saved)
        }
        guard queue.current != nil, !sync.marks.contains(mark), !isSameQueue(content.queue) else { return }
        offeredQueue = content
        notices.serverQueue = ServerQueueOffer(
            changedBy: content.queue.changedBy,
            updatedAt: content.queue.updatedAt,
            count: saved.entries.count,
            current: saved.entries[saved.currentIndex]
        )
    }

    private func restored(_ content: ServerQueueContent) -> RestoredQueue? {
        RestoredQueue(content.queue, segments: content.segments) { localFile($0) != nil }
    }

    private mutating func takeServerQueue() {
        guard let content = offeredQueue else { return }
        dismiss(.serverQueue)
        guard let saved = restored(content) else { return }
        sync.marks = [QueueMark(content.queue)]
        restore(saved)
    }

    /// Whether changing to the server's queue would make no difference.
    private func isSameQueue(_ other: ServerQueue) -> Bool {
        guard let own = serverQueueUpdate() else { return false }
        return own.isLike(ServerQueueUpdate(
            trackIds: other.trackIds, segments: other.segments, currentId: other.currentId,
            currentIndex: other.savedIndex, positionMs: other.positionMs
        ))
    }
}
