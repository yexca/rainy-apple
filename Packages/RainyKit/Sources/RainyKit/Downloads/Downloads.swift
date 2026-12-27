import Foundation
import Observation
import RainyAPI
import RainyModel
import RainyStore

/// The music on this device: what the listener wants to have here, and getting it.
///
/// This object knows everything about it from memory and changes that first. The database gets each change after that,
/// in the same order. The rules are in `docs/offline.md`.
@MainActor @Observable
public final class Downloads {
    // MARK: What screens show

    /// In the order they were added.
    public internal(set) var collections: [CollectionDownload] = []
    /// The songs that are being downloaded right now.
    public internal(set) var running: [SongDownload] = []
    /// How many songs come after those.
    public internal(set) var waitingCount = 0
    /// Those that wait, or were stopped, with a part of the file.
    private var interrupted: [SongDownload] = []
    /// How many songs are complete, and how much their files take.
    public private(set) var finishedCount = 0
    public private(set) var byteCount: Int64 = 0
    /// The songs that the server could not send again.
    public private(set) var onlyCopies: [SongDownload] = []
    /// Why nothing is downloaded. It can also be set while nothing waits.
    public internal(set) var pause: DownloadPause?
    /// Also allows personal hotspots, and any network in Low Data Mode. The app stores it.
    public var usesCellular: Bool {
        didSet { if usesCellular != oldValue { networkRulesChanged() } }
    }

    /// Whether there is any use in offering a download: the account may, and the device can keep it.
    public var canDownload: Bool { mayDownload == true && isReady }

    /// Whether the account may, as the server said last; nil when it was never asked.
    public internal(set) var mayDownload: Bool?
    var isReady = false
    /// Whether what goes with the songs is on its way.
    var isFindingDetails = false
    var songs: [Track.ID: SongDownload] = [:]
    var targets: [DownloadTarget: CollectionDownload] = [:]
    /// Songs that came to an end since nothing was on its way.
    private var endedCount = 0

    /// Answers at once, also for every row of a long list. Nil for a song that is not wanted here.
    public func song(_ id: Track.ID) -> SongDownload? { songs[id] }
    public func collection(_ target: DownloadTarget) -> CollectionDownload? { targets[target] }

    /// The songs of a collection with their details, in its order. Not all of them are here yet.
    public func tracks(of target: DownloadTarget) -> [Track] {
        targets[target]?.songs.compactMap { songs[$0]?.track } ?? []
    }

    /// Whether music would be lost for good with a download, because the server could not send it again. As with the
    /// removal itself, a song that something else has does not go with an album or a list.
    public func hasOnlyCopies(_ target: DownloadTarget) -> Bool {
        if case .song(let id) = target { return songs[id]?.isOnlyCopy == true }
        return targets[target]?.songs.contains { songs[$0]?.isOnlyCopy == true && claims[$0] == [target] } == true
    }

    /// Every song that is complete, in the order they were added. Observation tells nobody when they change.
    public var finishedTracks: [Track] { order.lazy.filter { $0.state == .finished }.map(\.track) }

    /// How far everything is that came since nothing was on its way, 0...1. Nil when nothing is.
    public var progress: Double? { tally?.progress }

    /// The same in songs.
    public var tally: DownloadTally? {
        let left = running.count + waitingCount
        guard left > 0 else { return nil }
        let parts = begun.reduce(0) { $0 + ($1.isStopped ? 0 : $1.progress) }
        return DownloadTally(songCount: endedCount + left, endedCount: endedCount, done: Double(endedCount) + parts)
    }

    /// Whether there is anything to do. Other than `progress`, this counts an album or a list whose songs the server
    /// did not tell yet, and what goes with songs that are complete.
    public var isUnderWay: Bool {
        running.count + waitingCount > 0 || isFindingDetails || collections.contains { $0.state == .running }
    }

    /// How much of a collection is here, 0...1. What cannot be had does not count as missing.
    public func progress(of target: DownloadTarget) -> Double {
        guard let collection = targets[target], collection.songCount > 0 else { return 0 }
        let ended = collection.finishedCount + collection.failures.values.reduce(0, +)
        let parts = begun.reduce(0) { $0 + (claims[$1.id]?.contains(target) == true ? $1.progress : 0) }
        return min((Double(ended) + parts) / Double(collection.songCount), 1)
    }

    /// Songs of which a part is here, on its way or not.
    private var begun: [SongDownload] { running + interrupted.filter { $0.state == .waiting } }

    // MARK: -

    @ObservationIgnored let client: APIClient
    @ObservationIgnored let outbox: Outbox
    @ObservationIgnored let canPlay: @MainActor (Track) -> Bool
    /// How much room is on the disk. Tests have their own.
    @ObservationIgnored let freeByteCount: @MainActor (AccountStore) -> Int64?
    @ObservationIgnored let now: () -> Date
    @ObservationIgnored let sleep: @Sendable (Duration) async throws -> Void

    /// Whether playback evens out how loud songs are.
    @ObservationIgnored var levelsLoudness: () -> Bool = { false }
    /// Hears that the session is over.
    @ObservationIgnored var onSignedOut: () -> Void = {}
    /// Hears that the server answered.
    @ObservationIgnored var onAnswer: () -> Void = {}

    /// Set once it is open.
    @ObservationIgnored private(set) var store: AccountStore?
    @ObservationIgnored private let opening: Task<AccountStore, Never>
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// The last thing that was given to the database.
    @ObservationIgnored private var writing: Task<Bool, Never>?
    @ObservationIgnored private(set) var isClosed = false
    /// Whether nothing may begin, because the app is about to be suspended.
    @ObservationIgnored private(set) var isResting = false

    /// Every song, in the order they were added.
    @ObservationIgnored var order: [SongDownload] = []
    /// Which collections have a song.
    @ObservationIgnored var claims: [Track.ID: Set<DownloadTarget>] = [:]
    /// The songs that wait for their turn.
    @ObservationIgnored var queue: [SongDownload] = []

    /// Waits to try again.
    @ObservationIgnored private var pausing: Task<Void, Never>?
    /// Tries in a row that got nothing done.
    @ObservationIgnored var failures = 0
    /// Whether a request got no answer at all since the last try began.
    @ObservationIgnored private var isServerAway = false
    /// Songs whose file did not play since the app started.
    @ObservationIgnored var replaced: Set<Track.ID> = []

    @ObservationIgnored var detailWork: Task<Void, Never>?
    /// Finished songs the server was not asked for the details of.
    @ObservationIgnored var withoutDetails: [SongDownload] = []
    /// Pictures of collections that may not be here yet.
    @ObservationIgnored var missingCovers: [String] = []
    @ObservationIgnored var loudnessWork: Task<Void, Never>?
    @ObservationIgnored var unmeasured: [Track.ID] = []

    @ObservationIgnored var checkWork: Task<Void, Never>?
    @ObservationIgnored var checks: [Check] = []
    /// What the server answered with `429` or `5xx` since the last round, once for each time.
    @ObservationIgnored var busyChecks: [Check] = []
    @ObservationIgnored var busyDetails: [AnyHashable] = []
    @ObservationIgnored var isRoundWanted = false
    @ObservationIgnored var roundBegan: Date?
    @ObservationIgnored var roundAlarm: Task<Void, Never>?

    /// After a try that did not work. The last one is for all that follow.
    private static let pauses: [Duration] = [2, 8, 30, 120, 300].map { .seconds($0) }

    init(
        _ client: APIClient, store: Task<AccountStore, Never>, outbox: Outbox, usesCellular: Bool = false,
        canPlay: @escaping @MainActor (Track) -> Bool,
        freeByteCount: @escaping @MainActor (AccountStore) -> Int64? = { $0.freeByteCount },
        now: @escaping () -> Date, sleep: @escaping @Sendable (Duration) async throws -> Void
    ) {
        self.client = client
        opening = store
        self.outbox = outbox
        self.usesCellular = usesCellular
        self.canPlay = canPlay
        self.freeByteCount = freeByteCount
        self.now = now
        self.sleep = sleep
    }

    // MARK: The beginning and the end

    /// Returns when `file(of:)` can answer. The rest is read after that.
    func open() async {
        let store = await opening.value
        guard !isClosed else { return }
        self.store = store
        loading = Task { await load(from: store) }
    }

    private func load(from store: AccountStore) async {
        // A demo server lets nobody download.
        guard store.isLasting, client.credential.token != nil else {
            pause = store.isLasting ? .notAllowed : .noStorage
            return
        }
        guard let saved = try? await store.savedDownloads() else { return pause = .noStorage }
        let status = try? await store.snapshot(of: Endpoint.status.key)
        guard !isClosed else { return }
        mayDownload = status.flatMap { Endpoint.status.read($0.content) }?.mayDownload
        if mayDownload == false { pause = .notAllowed }
        add(saved.collections)
        add(saved.downloads)
        for song in order where song.failure == .unsupported && canPlay(song.track) {
            update(song) { $0.failure = nil }
        }
        for song in order where song.record.state == .waiting && song.record.totalByteCount != nil {
            song.show(store.byteCount(of: song.record))
        }
        withoutDetails = order.filter { $0.record.state == .finished && !$0.record.hasDetails }
        missingCovers = collections.compactMap(\.coverArt)
        isReady = true
        rebuildQueue()
        wantRound()
        goOn()
    }

    /// Stops everything at once. What is there of a file stays for the next session.
    func cancel() {
        isClosed = true
        for task in [pausing, roundAlarm] + work { task?.cancel() }
    }

    /// Returns when nothing is written any more.
    func close() async {
        cancel()
        await loading?.value
        for task in work { await task.value }
        _ = await writing?.value
    }

    /// The app may not go on in the background any more. Stops everything where it is and begins nothing, whatever
    /// happens to the network or the server: music may still play, and the app hears of both. Only `endRest()` and
    /// the listener's next download end this.
    /// - Returns: When all that came is written.
    public func rest() async {
        guard !isClosed else { return }
        isResting = true
        let work = work
        for task in work { task.cancel() }
        for task in work { await task.value }
        _ = await writing?.value
        // If the listener came back in the meantime, some of it was still ending when everything went on.
        if !isResting { goOn() }
    }

    /// The app is in front. `wake()` goes on.
    func endRest() { isResting = false }

    private var work: [Task<Void, Never>] {
        running.compactMap(\.transfer) + [detailWork, loudnessWork, checkWork].compactMap(\.self)
    }

    // MARK: The database

    /// One thing is written after the other, so that the database ends up with what is in memory.
    @discardableResult
    func write(_ work: @escaping @Sendable (AccountStore) async throws -> Void) -> Task<Bool, Never> {
        let task = Task { [weak self, opening, writing] in
            _ = await writing?.value
            do {
                try await work(opening.value)
                return true
            } catch {
                self?.hold(AccountStore.isDiskFull(error) ? .noSpace : .noStorage)
                return false
            }
        }
        writing = task
        return task
    }

    // MARK: Going on

    /// Starts whatever can be done now.
    func goOn() {
        guard isReady, !isClosed, !isResting, !isWaiting, pause != .signedOut else { return }
        startChecks()
        guard pause == nil || pause == .noAnswer else { return }
        startTransfers()
        startDetails()
    }

    /// The network, the server, or the disk may be different from when something failed last.
    func wake() {
        failures = 0
        for song in queue { song.strikes = 0 }
        stopWaiting()
        switch pause {
        case .needsWiFi, .lowDataMode, .noSpace, .noStorage:
            if isReady { pause = mayDownload == false ? .notAllowed : nil }
        // This one ends when the server answers.
        case .noAnswer, .notAllowed, .signedOut, nil: break
        }
        if isReady, pause == .notAllowed { check(.permission) }
        goOn()
    }

    /// Whether there is going to be another try after a while.
    var isWaiting: Bool { pausing != nil }

    /// Somebody got an answer of the server. When it was away, that ends the wait. After a `429` or `5xx` it does not:
    /// that was about one request, and the answer to another says nothing about it.
    func serverAnswered() {
        if isServerAway {
            endWait()
        } else if !isWaiting {
            if pause == .noAnswer { pause = nil }
            // While a file is on its way, only that one tells whether the server has the files.
            if running.isEmpty { failures = 0 }
        }
    }

    /// The same, for an answer that this object got.
    func answered() {
        serverAnswered()
        onAnswer()
    }

    /// Goes on at once, because nothing is in the way any more. A wait never ends without that: nobody else would.
    func endWait() {
        failures = 0
        stopWaiting()
        if pause == .noAnswer { pause = nil }
        goOn()
    }

    private func stopWaiting() {
        pausing?.cancel()
        pausing = nil
        isServerAway = false
    }

    /// Nothing new begins until this is over.
    /// - Parameter isAway: For `noAnswer`, that nobody answered at all.
    func hold(_ reason: DownloadPause, isAway: Bool = true) {
        guard !isClosed, pause != .signedOut else { return }
        guard reason == .noAnswer else {
            pause = reason
            for song in running { song.transfer?.cancel() }
            return
        }
        // Small requests go on under any other reason, so they need the next try as well.
        if pause == nil { pause = .noAnswer }
        if isAway { isServerAway = true }
        guard !isWaiting else { return }
        let delay = Self.pauses[min(failures, Self.pauses.count - 1)]
        failures += 1
        pausing = Task { [weak self, sleep] in
            guard (try? await sleep(delay)) != nil, !Task.isCancelled else { return }
            self?.stopWaiting()
            self?.goOn()
        }
    }

    /// The session is over. The next one of the account goes on.
    func waitForSignIn() {
        hold(.signedOut)
        for task in [detailWork, loudnessWork, checkWork] { task?.cancel() }
    }

    private func networkRulesChanged() {
        // A request that runs has the old rule, and goes on from where it is.
        for song in running { song.transfer?.cancel() }
        wake()
    }

    /// Sends a small request. When that does not work for a reason that has nothing to do with it, everything waits.
    func ask<Response>(_ endpoint: Endpoint<Response>) async throws(Refusal) -> (answer: Response, data: Data) {
        do {
            let answer = try await client.load(endpoint)
            answered()
            return answer
        } catch {
            throw refusal(error)
        }
    }

    /// Decides what an error means for everything else.
    func refusal(_ error: APIError) -> Refusal {
        switch error {
        case .canceled: return .later
        case .unreachable, .invalidAnswer:
            hold(.noAnswer)
            return .later
        case .server(status: 429, _, _), .server(status: 500..., _, _):
            hold(.noAnswer, isAway: false)
            return .busy
        case .server(status: 401, _, _):
            waitForSignIn()
            onSignedOut()
            return .later
        case .server(status: 404, _, _): return .notFound
        case .server: return .refused
        }
    }

    enum Refusal: Error {
        case notFound, refused
        /// The answer is not about the request, so it is to be asked again.
        case later
        /// The same, but the server did answer: `429` or `5xx`. It may say that about this one request for ever.
        case busy

        /// Whether nobody knows yet what the server says.
        var isOpen: Bool { self == .later || self == .busy }
    }

    /// How often something is asked for that the server is always too busy for. After that, the next round tries again.
    static let busyLimit = 3
}

// MARK: - What is here

extension Downloads {
    /// The original of a song, for the player.
    func file(of track: Track.ID) -> URL? { store?.file(of: track) }

    private func add(_ records: [SavedCollection]) {
        let new = records.map(CollectionDownload.init)
        collections += new
        targets.merge(new.map { ($0.target, $0) }) { _, new in new }
        for collection in new {
            for id in Set(collection.songs) {
                claims[id, default: []].insert(collection.target)
                if let song = songs[id] { collection.recount(from: nil, to: song.state) }
            }
        }
    }

    func add(_ record: SavedCollection) { add([record]) }

    /// Adds songs after the collections that have them.
    func add(_ records: [Download]) {
        let new = records.map(SongDownload.init)
        order += new
        songs.merge(new.map { ($0.id, $0) }) { _, new in new }
        for song in new {
            count(song)
            for target in claims[song.id] ?? [] { targets[target]?.recount(from: nil, to: song.state) }
        }
        findOnlyCopies()
    }

    /// Changes a song, and what depends on it.
    func update(_ song: SongDownload, _ change: (SongDownload) -> Void) { update([song], change) }

    /// The same for many at once. What depends on all songs is only found out once.
    func update(_ songs: [SongDownload], _ change: (SongDownload) -> Void) {
        var changesOnlyCopies = false
        for song in songs {
            let (state, isOnlyCopy) = (song.state, song.isOnlyCopy)
            change(song)
            song.publish()
            count(song)
            if song.isOnlyCopy != isOnlyCopy { changesOnlyCopies = true }
            guard song.state != state else { continue }
            for target in claims[song.id] ?? [] { targets[target]?.recount(from: state, to: song.state) }
        }
        if changesOnlyCopies { findOnlyCopies() }
    }

    private func findOnlyCopies() {
        let new = order.filter(\.isOnlyCopy)
        if !new.isEmpty || !onlyCopies.isEmpty { onlyCopies = new }
    }

    private func count(_ song: SongDownload) { count(song, as: song.fileByteCount) }

    /// - Parameter size: How much its file takes; nil for a song that is not complete.
    private func count(_ song: SongDownload, as size: Int64?) {
        let old = song.countedByteCount
        guard size != old else { return }
        song.countedByteCount = size
        byteCount += (size ?? 0) - (old ?? 0)
        if (size == nil) != (old == nil) { finishedCount += size == nil ? -1 : 1 }
    }

    /// Gives a collection other songs. Those that are new to this device have to be added after this.
    /// - Returns: The songs that nothing has any more. They still have to be removed.
    func setSongs(_ ids: [Track.ID], of collection: CollectionDownload) -> [Track.ID] {
        let (old, new) = (Set(collection.songs), Set(ids))
        for id in new.subtracting(old) {
            claims[id, default: []].insert(collection.target)
            if let song = songs[id] { collection.recount(from: nil, to: song.state) }
        }
        var unclaimed: [Track.ID] = []
        for id in old.subtracting(new) {
            claims[id]?.remove(collection.target)
            if let song = songs[id] { collection.recount(from: song.state, to: nil) }
            if claims[id]?.isEmpty != false {
                claims[id] = nil
                unclaimed.append(id)
            }
        }
        collection.record.members = ids
        return unclaimed
    }

    func remove(_ collection: CollectionDownload) {
        collections.removeAll { $0 === collection }
        targets[collection.target] = nil
        unpinPage(of: collection.target)
    }

    /// Its page is one of many now, and goes when nobody looks at it for long.
    private func unpinPage(of target: DownloadTarget) {
        guard let request = target.page else { return }
        write { try await $0.setSnapshotPinned(false, of: request) }
    }

    /// Forgets songs, and tells the edit to remove everything about them.
    func remove(_ ids: [Track.ID], _ edit: inout DownloadEdit) {
        guard !ids.isEmpty else { return }
        let removed = Set(ids)
        for id in removed {
            guard let song = songs[id] else { continue }
            song.transfer?.cancel()
            count(song, as: nil)
            edit.removedTracks.append(id)
            edit.removedSnapshots += Self.snapshots(of: id)
        }
        songs = songs.filter { !removed.contains($0.key) }
        order.removeAll { removed.contains($0.id) }
        withoutDetails.removeAll { removed.contains($0.id) }
        findOnlyCopies()
    }

    /// Whether this song is still the one everybody means. It may have been removed, and downloaded once more.
    func isCurrent(_ song: SongDownload) -> Bool { songs[song.id] === song && !isClosed }

    /// A collection that is stopped keeps what it has, and no more comes.
    private func isWanted(_ song: SongDownload) -> Bool {
        claims[song.id]?.contains { targets[$0]?.record.isStopped == false } == true
    }

    func rebuildQueue() {
        for song in running where !isWanted(song) { song.transfer?.cancel() }
        queue = order.filter { song in
            let isWaiting = song.record.state == .waiting
            let isStopped = isWaiting && !isWanted(song)
            if song.isStopped != isStopped { song.isStopped = isStopped }
            return isWaiting && !isStopped && song.transfer == nil
        }
        if waitingCount != queue.count { waitingCount = queue.count }
        let interrupted = order.filter { $0.state == .waiting && $0.progress > 0 }
        if !interrupted.isEmpty || !self.interrupted.isEmpty { self.interrupted = interrupted }
        startOverWhenDone()
    }

    /// Nobody waits for this song any more.
    func countEnd() { endedCount += 1 }

    /// What is added from now on has a progress of its own.
    func startOverWhenDone() {
        if running.isEmpty, queue.isEmpty, endedCount != 0 { endedCount = 0 }
    }

    /// The pictures of everything that is here.
    func removeUnusedCovers() {
        var covers = Set(order.map(\.track.coverArt))
        covers.formUnion(collections.compactMap(\.coverArt))
        missingCovers.removeAll { !covers.contains($0) }
        write { [covers] in try await $0.removeCovers(except: covers) }
    }
}

// MARK: - What the listener does

extension Downloads {
    /// Downloads an album or a show, and keeps it as it is on the server. One that was stopped goes on.
    public func download(_ album: Album) { want(.album(album.id)) { $0.album = album } }
    public func download(_ playlist: Playlist) { want(.playlist(playlist.id)) { $0.playlist = playlist } }
    public func downloadFavorites() { want(.favorites) { _ in } }

    /// Downloads one song, also one that was removed from an album that stays.
    public func download(_ track: Track) {
        want(.song(track.id), adding: songs[track.id] == nil ? [newDownload(track)] : []) {
            $0.members = [track.id]
            $0.checkedAt = now()
        }
        tryAgain([track.id], alsoRemoved: true)
    }

    private func want(
        _ target: DownloadTarget, adding new: [Download] = [], _ describe: (inout SavedCollection) -> Void
    ) {
        guard canDownload else { return }
        var record = targets[target]?.record ?? SavedCollection(target.collection)
        describe(&record)
        record.isStopped = false
        if let collection = targets[target] { collection.record = record } else { add(record) }
        var edit = DownloadEdit()
        edit.collections = [record]
        edit.members = [record.collection: record.members]
        edit.downloads = new
        add(new)
        write { [edit] in try await $0.apply(edit) }
        if case .song = target {} else { check(.collection(target), isUrgent: true) }
        tryAgain(record.members, alsoRemoved: false)
    }

    /// Stops the download of a collection. The songs that are there stay, and `download` goes on with the others.
    public func stop(_ target: DownloadTarget) {
        guard let collection = targets[target], !collection.record.isStopped else { return }
        collection.record.isStopped = true
        save(collection)
        rebuildQueue()
        goOn()
    }

    /// Removes a collection, and its songs unless another one has them. A single song goes in any case: an album or a
    /// list that has it does without it.
    public func remove(_ target: DownloadTarget) {
        var edit = DownloadEdit()
        if let collection = targets[target] {
            let unclaimed = setSongs([], of: collection)
            remove(collection)
            edit.removedCollections = [target.collection]
            remove(unclaimed, &edit)
        }
        if case .song(let id) = target, let song = songs[id] {
            song.transfer?.cancel()
            update(song) {
                $0.record = $0.record.startedOver(keepsFile: false)
                $0.failure = .removed
            }
            withoutDetails.removeAll { $0 === song }
            edit.downloads = [song.record]
            edit.removedSnapshots += Self.snapshots(of: id)
        }
        commit(edit)
    }

    public func removeAll() {
        var edit = DownloadEdit()
        edit.removedCollections = collections.map(\.target.collection)
        let all = order.map(\.id)
        for collection in collections {
            _ = setSongs([], of: collection)
            unpinPage(of: collection.target)
        }
        collections = []
        targets = [:]
        remove(all, &edit)
        commit(edit)
    }

    /// Something was removed.
    private func commit(_ edit: DownloadEdit) {
        write { [edit] in try await $0.apply(edit) }
        removeUnusedCovers()
        rebuildQueue()
        // There is more room now.
        wake()
    }

    /// Tries everything again that did not work.
    public func retry() {
        tryAgain(order.map(\.id), alsoRemoved: false)
    }

    /// The same for the songs of one collection.
    public func retry(_ target: DownloadTarget) { tryAgain(targets[target]?.songs ?? [], alsoRemoved: false) }

    private func tryAgain(_ ids: [Track.ID], alsoRemoved: Bool) {
        var changed: [Download] = []
        for id in Set(ids) {
            guard let song = songs[id], song.record.state == .failed, song.failure != .unsupported,
                  alsoRemoved || song.failure != .removed else { continue }
            update(song) { $0.failure = nil }
            changed.append(song.record)
        }
        save(changed)
        rebuildQueue()
        endRest()
        wake()
    }

    func newDownload(_ track: Track) -> Download {
        var download = Download(track)
        if !canPlay(track) { download.failure = DownloadFailure.unsupported.rawValue }
        return download
    }

    func save(_ downloads: [Download]) {
        guard !downloads.isEmpty else { return }
        var edit = DownloadEdit()
        edit.downloads = downloads
        write { [edit] in try await $0.apply(edit) }
    }

    func save(_ collection: CollectionDownload) {
        var edit = DownloadEdit()
        edit.collections = [collection.record]
        write { [edit] in try await $0.apply(edit) }
    }
}
