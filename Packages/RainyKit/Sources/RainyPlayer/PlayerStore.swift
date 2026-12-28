import Foundation
import Observation
import RainyModel

/// The player as screens use it: what to show, and what the listener can do.
///
/// It runs `PlayerState`: hands it every event, does what comes back, and feeds the answers in as events. Properties
/// change only when their value does, so a view that shows the queue is not drawn again because playback goes on.
@MainActor @Observable
public final class PlayerStore {
    /// The entries in the order they play.
    public private(set) var queue: [QueueEntry] = []
    /// Nil only for an empty queue.
    public private(set) var currentIndex: Int?
    public private(set) var current: QueueEntry?

    /// Whether the listener wants sound: the play button shows "pause". `phase` tells what comes of it.
    public private(set) var isPlaying = false
    public private(set) var phase = PlaybackPhase.empty
    /// Where the current entry is. It does not change while playback goes on: ask it for the position when drawing.
    public private(set) var clock = PlaybackClock()
    /// What the server makes of the current entry's file; nil when the file plays as it is. Before anything is loaded,
    /// it is what would be.
    public private(set) var conversion: Transcode?
    /// False for a station, and until it is known where an episode goes on.
    public private(set) var canSkip = false

    /// The server does not answer, or there is no network. Songs play only when they are on this device, and it lasts
    /// until the server answers.
    public private(set) var isOffline = false
    /// What the system says. A station needs no more than this.
    public private(set) var hasNetwork = true

    public private(set) var isShuffled = false
    public private(set) var repeatMode: RepeatMode
    public private(set) var isInfinite: Bool
    /// The queue ended, and playback goes on when infinite mode has found more songs.
    public private(set) var awaitsSongs = false
    /// Where the slider is, 0...1.
    public private(set) var volume: Double
    public private(set) var isMuted: Bool

    public private(set) var stopTimer = StopTimer()
    public private(set) var notices = PlayerNotices()

    /// Everything the listener can choose, also what has a command of its own. The app stores it when it changes.
    public var settings: PlayerSettings {
        get { storedSettings }
        set { send(.change(newValue)) }
    }

    private var storedSettings: PlayerSettings

    @ObservationIgnored private var state: PlayerState
    @ObservationIgnored private var events: [PlayerEvent] = []
    @ObservationIgnored private var isHandlingEvents = false

    @ObservationIgnored private let engine: any AudioEngine
    @ObservationIgnored private let controls: any MediaControls
    @ObservationIgnored private let services: any PlayerServices
    @ObservationIgnored private let archive: any QueueArchive
    @ObservationIgnored private let time: TimeSource

    @ObservationIgnored private var alarm: (at: TimeInterval, task: Task<Void, Never>)?
    @ObservationIgnored private var lookups: [PlayerEffect.Lookup: Task<Void, Never>] = [:]
    /// Requests that must arrive even when the player has moved on.
    @ObservationIgnored private var writes: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var writeCount = 0
    @ObservationIgnored private var bookmarkWrites: [Track.ID: Int] = [:]
    @ObservationIgnored private var queueWrite: Int?
    @ObservationIgnored private var nowPlayingReport: Task<Void, Never>?

    /// `restore()` brings back the queue from last time.
    public convenience init(
        engine: any AudioEngine,
        controls: any MediaControls,
        services: any PlayerServices,
        archive: any QueueArchive,
        settings: PlayerSettings = PlayerSettings()
    ) {
        self.init(
            engine: engine, controls: controls, services: services, archive: archive, settings: settings, time: .system
        )
    }

    init(
        engine: any AudioEngine,
        controls: any MediaControls,
        services: any PlayerServices,
        archive: any QueueArchive,
        settings: PlayerSettings,
        time: TimeSource
    ) {
        self.engine = engine
        self.controls = controls
        self.services = services
        self.archive = archive
        self.time = time
        storedSettings = settings
        repeatMode = settings.repeatMode
        isInfinite = settings.isInfinite
        volume = settings.volume
        isMuted = settings.isMuted
        state = PlayerState(settings: settings, canPlay: engine.canPlay, localFile: services.localFile)
        engine.onSignal = { [weak self] ticket, signal in self?.send(.signal(ticket, signal)) }
        engine.onSystemEvent = { [weak self] event in self?.send(.system(event)) }
        controls.onCommand = { [weak self] command in self?.send(.remote(command)) }
    }
}

/// Where the player gets the time from; tests have their own.
struct TimeSource {
    var now: @MainActor () -> Moment
    var sleep: @Sendable (TimeInterval) async throws -> Void

    static let system = TimeSource(now: { .now }, sleep: { try await Task.sleep(for: .seconds($0)) })
}

// MARK: - Commands

extension PlayerStore {
    /// Replaces the queue and plays. `index` is the song the listener chose; leave it out to play a list as a whole.
    /// `shuffled` turns shuffle on or off; leave it out to keep what is set.
    public func play(_ entries: [QueueEntry], startingAt index: Int? = nil, shuffled: Bool? = nil) {
        send(.playList(entries, startingAt: index, shuffled: shuffled))
    }

    public func play(_ tracks: [Track], startingAt index: Int? = nil, shuffled: Bool? = nil) {
        play(tracks.map { QueueEntry($0) }, startingAt: index, shuffled: shuffled)
    }

    public func playNext(_ entries: [QueueEntry]) { send(.playNext(entries)) }
    public func playNext(_ tracks: [Track]) { playNext(tracks.map { QueueEntry($0) }) }
    public func addToQueue(_ entries: [QueueEntry]) { send(.addToQueue(entries)) }
    public func addToQueue(_ tracks: [Track]) { addToQueue(tracks.map { QueueEntry($0) }) }

    public func play() { send(.play) }
    public func pause() { send(.pause) }
    public func togglePlayPause() { send(.togglePlayPause) }
    public func next() { send(.next) }
    public func previous() { send(.previous) }
    /// Plays an entry of the queue.
    public func jump(to entry: QueueEntry.ID) { send(.jump(to: entry)) }
    /// `position` counts from the start of the entry.
    public func seek(to position: TimeInterval) { send(.seek(to: position)) }
    /// Moves by some seconds from where the entry is, back when they are negative. Does nothing unless `canSkip`.
    public func skip(by seconds: TimeInterval) { send(.skip(by: seconds)) }

    public func remove(_ entries: Set<QueueEntry.ID>) { send(.remove(entries)) }
    /// Puts entries before another one, or at the end.
    public func move(_ entries: Set<QueueEntry.ID>, before target: QueueEntry.ID?) {
        send(.move(entries, before: target))
    }
    public func clearQueue() { send(.clearQueue) }
    /// Removes what comes after the current entry.
    public func clearUpcoming() { send(.clearUpcoming) }

    public func setShuffled(_ isOn: Bool) { send(.setShuffled(isOn)) }
    public func setRepeatMode(_ mode: RepeatMode) { settings.repeatMode = mode }
    public func setInfinite(_ isOn: Bool) { settings.isInfinite = isOn }
    public func setMuted(_ isOn: Bool) { settings.isMuted = isOn }
    /// Moving the slider also unmutes.
    public func setVolume(_ volume: Double) {
        var new = settings
        new.volume = volume
        if new.volume > 0 { new.isMuted = false }
        settings = new
    }

    /// Stops playback after a time.
    public func sleep(afterMinutes minutes: Int) { send(.sleep(minutes: minutes)) }
    public func extendSleep(byMinutes minutes: Int) { send(.extendSleep(minutes: minutes)) }
    /// Does nothing while a station plays, which has no end.
    public func sleepAtEndOfEntry() { send(.setSleep(.endOfEntry)) }
    public func cancelSleep() { send(.setSleep(nil)) }

    public func putBackLeftOutSongs() { send(.putBackLeftOutSongs) }
    /// Changes to the queue another app left on the server, paused.
    public func takeServerQueue() { send(.takeServerQueue) }
    public func dismiss(_ notice: PlayerNotices.Kind) { send(.dismiss(notice)) }
}

// MARK: - Questions

extension PlayerStore {
    /// Whether a song plays from a file on this device. Observation tells nobody when that changes.
    public func hasFile(_ track: Track) -> Bool { state.file(of: track) != nil }
}

// MARK: - What the app tells the player

extension PlayerStore {
    /// Brings back the queue from last time, paused, and looks whether another app changed the server's. Call it once,
    /// before anything else or not at all.
    public func restore() async {
        send(.deviceQueue(await archive.load()))
        send(.serverQueue(try? await Self.serverQueue(from: services)))
    }

    /// The system has a network now, another one than before, or none. Call it for the first network, too.
    /// - Parameter isMetered: Data may cost there.
    public func networkChanged(isAvailable: Bool, isMetered: Bool = false) {
        send(.networkChanged(isAvailable: isAvailable, isMetered: isMetered))
    }

    /// The app came to the front, or something else says that the server may answer again.
    public func checkConnection() { send(.connectionMayBeBack) }

    /// The app goes to the background. Returns when everything is saved.
    public func enterBackground() async {
        send(.enteredBackground)
        await finishWrites()
    }

    /// Another player takes over: stops, and saves what is not saved yet. This one does nothing after that.
    public func close() async {
        close(forgetsQueue: false)
        await finishWrites()
    }

    /// The account is about to be signed out: like `close()`, and removes the queue from this device.
    public func signOut() async {
        close(forgetsQueue: true)
        await finishWrites()
        await archive.clear()
    }

    private func close(forgetsQueue: Bool) {
        send(.close(forgetsQueue: forgetsQueue))
        engine.onSignal = nil
        engine.onSystemEvent = nil
        controls.onCommand = nil
    }

    /// The listener did something in the app. Moving a pointer counts, so this can be called often.
    public func noteActivity() {
        if storedSettings.stopsWhenAway { send(.activity) }
    }

    /// Details of tracks changed, such as a star. Their entries stay the same.
    public func update(_ tracks: [Track]) { send(.update(tracks)) }

    private nonisolated static func serverQueue(from services: any PlayerServices) async throws -> ServerQueueContent {
        let queue = try await services.serverQueue()
        let tracks = Set(zip(queue.trackIds, queue.segments).lazy.filter { $1 > 0 }.map(\.0))
        let segments = try await withThrowingTaskGroup(of: (Track.ID, [TrackSegment]).self) { group in
            var segments: [Track.ID: [TrackSegment]] = [:]
            for (index, track) in tracks.enumerated() {
                // A few at a time: a queue can have songs of hundreds of files.
                if index >= 6, let (track, found) = try await group.next() { segments[track] = found }
                group.addTask { (track, try await services.segments(of: track)) }
            }
            for try await (track, found) in group { segments[track] = found }
            return segments
        }
        return ServerQueueContent(queue: queue, segments: segments)
    }
}

// MARK: - Events

extension PlayerStore {
    /// What an effect sets off waits its turn: the state never hears an event while it handles another one.
    private func send(_ event: PlayerEvent) {
        events.append(event)
        guard !isHandlingEvents else { return }
        isHandlingEvents = true
        while !events.isEmpty {
            state.handle(events.removeFirst(), at: time.now()).forEach(run)
        }
        isHandlingEvents = false
        publish()
        setAlarm()
    }

    /// Observation tells nobody of a value that stays the same.
    private func publish() {
        queue = state.queue.entries
        currentIndex = state.queue.currentIndex
        current = state.queue.current
        isPlaying = state.isPlaying
        phase = state.phase
        clock = state.clock
        conversion = state.conversion
        canSkip = state.canSkip
        isOffline = state.isServerAway
        hasNetwork = state.hasNetwork
        isShuffled = state.queue.isShuffled
        repeatMode = state.settings.repeatMode
        isInfinite = state.settings.isInfinite
        awaitsSongs = state.awaitsSongs
        volume = state.settings.volume
        isMuted = state.settings.isMuted
        stopTimer = state.stopTimer
        notices = state.notices
        storedSettings = state.settings
    }

    /// One timer is enough: the state knows what comes next.
    private func setAlarm() {
        guard let delay = state.secondsUntilNextStep else {
            alarm?.task.cancel()
            alarm = nil
            return
        }
        let deadline = time.now().uptime + delay
        if let alarm, abs(alarm.at - deadline) < 0.01 { return }
        alarm?.task.cancel()
        let sleep = time.sleep
        alarm = (deadline, Task { [weak self] in
            try? await sleep(delay)
            guard !Task.isCancelled, let self else { return }
            alarm = nil
            send(.timePassed)
        })
    }
}

// MARK: - Effects

extension PlayerStore {
    private func run(_ effect: PlayerEffect) {
        switch effect {
        case .load(let request): engine.load(request)
        case .preload(let request): engine.preload(request)
        case .cancelPreload: engine.cancelPreload()
        case .play: engine.play()
        case .pause: engine.pause()
        case .stop: engine.stop()
        case .seek(let time): engine.seek(to: time)
        case .setGain(let gain, let ticket, let duration): engine.setGain(gain, for: ticket, over: duration)
        case .setRate(let rate, let ticket): engine.setRate(rate, for: ticket)
        case .setVolume(let volume, let duration): engine.setVolume(volume, over: duration)
        case .show(let info): controls.show(info)

        case .checkServer(let question):
            look(up: .server) { [services] in .serverState(await services.checkServer(), question: question) }
        case .reportBrokenFile(let file, let track): services.localFileIsBroken(file, of: track)
        case .readBookmark(let track): readBookmark(of: track)
        case .findSongs(let request):
            look(up: .songs) { [services] in
                let songs = try? await services.songs(
                    like: request.seeds, excluding: request.excluding, limit: SongSearch.Request.size
                )
                return .songs(songs, request: request.number)
            }
        case .measureLoudness(let track):
            look(up: .loudness) { [services] in
                .loudness(await result { () throws(ServiceError) in try await services.loudness(of: track) }, of: track)
            }
        case .cancel(let lookup): lookups.removeValue(forKey: lookup)?.cancel()

        case .saveBookmark(let position, let track): saveBookmark(position, for: track)
        case .reportNowPlaying(let track):
            // Only the latest one is true.
            nowPlayingReport?.cancel()
            nowPlayingReport = Task { [services] in await services.reportNowPlaying(track) }
        case .submitPlay(let track, let date):
            write { [services] in
                await services.submitPlay(of: track, startedAt: date)
                return nil
            }
        case .saveServerQueue(let queue):
            queueWrite = write(after: queueWrite) { [services] in
                do {
                    try await services.saveQueue(queue)
                    return .serverQueueSaved(true)
                } catch {
                    return .serverQueueSaved(false)
                }
            }
        case .archive(let queue): archive.save(queue)
        case .archivePlace(let place): archive.save(place)
        case .clearArchive: archive.save(ArchivedQueue(entries: [], originalOrder: nil))
        }
    }

    /// Asks for something that the player may stop waiting for.
    private func look(up lookup: PlayerEffect.Lookup, _ question: @escaping @Sendable () async -> PlayerEvent) {
        lookups[lookup]?.cancel()
        lookups[lookup] = Task { [weak self] in
            let answer = await question()
            if !Task.isCancelled { self?.send(answer) }
        }
    }

    /// Writes that replace each other have to arrive in their order, so one waits for the one before.
    @discardableResult
    private func write(after number: Int? = nil, _ request: @escaping @Sendable () async -> PlayerEvent?) -> Int {
        let earlier = number.flatMap { writes[$0] }
        writeCount += 1
        let number = writeCount
        writes[number] = Task {
            await earlier?.value
            let answer = await request()
            writes[number] = nil
            if let answer { send(answer) }
        }
        return number
    }

    private func saveBookmark(_ position: TimeInterval?, for track: Track.ID) {
        bookmarkWrites[track] = write(after: bookmarkWrites[track]) { [services] in
            do {
                try await services.setBookmark(position, for: track)
                return nil
            } catch {
                return .bookmarkNotSaved(track)
            }
        }
    }

    /// The listener may come right back to an episode: its last position has to arrive before it is read.
    private func readBookmark(of track: Track.ID) {
        let earlier = bookmarkWrites[track].flatMap { writes[$0] }
        look(up: .bookmark) { [services] in
            await earlier?.value
            return .bookmark(
                await result { () throws(ServiceError) in try await services.bookmark(for: track) }, of: track
            )
        }
    }

    private func finishWrites() async {
        while let write = writes.values.first { await write.value }
        await archive.flush()
    }
}

private func result<Value: Sendable>(
    _ request: @Sendable () async throws(ServiceError) -> Value
) async -> Result<Value, ServiceError> {
    do { return .success(try await request()) } catch { return .failure(error) }
}
