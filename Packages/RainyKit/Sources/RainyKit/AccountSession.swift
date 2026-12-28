import Foundation
import Network
import Observation
import RainyAPI
import RainyAudio
import RainyModel
import RainyPlayer
import RainyStore

/// One signed-in account: the way to its server, its player, and what keeps both up to date.
///
/// The lock screen and the audio session exist once, so the app has one of these at a time and ends it with `close()`
/// or `signOut()` before it makes the next. What else is up to the app is in `docs/architecture.md`.
@MainActor @Observable
public final class AccountSession {
    /// Gives the picture that the lock screen shows where a cover is missing. Nil to show none.
    public typealias Placeholder = SystemMediaControls.Placeholder
    public typealias Picture = SystemMediaControls.Picture

    public let client: APIClient
    public let player: PlayerStore
    /// What the listener did and the server was not told yet.
    public let outbox: Outbox
    /// The music on this device.
    public let downloads: Downloads

    /// Goes up whenever anything in the library may have changed: what was loaded before is out of date.
    public private(set) var libraryVersion = 0
    /// Everybody who listens now. It stands still while the app is in the background.
    public private(set) var listeners: [NowPlayingEntry] = []
    /// Changes when the server took a position in an episode or a play. It stands still while the app is in the
    /// background, and `libraryVersion` goes up when it comes back.
    public private(set) var progress = ListeningProgress()

    /// Plays, stars, and positions that the server does not have yet. Signing out loses those it cannot send.
    public var unsentCount: Int { outbox.changes.count }

    /// Hears what the server said to a star that was set or removed here.
    @ObservationIgnored public var onStarAnswer: (StarAnswer) -> Void = { _ in }

    /// The server ended the session. To go on, the app closes this object, signs in with the same credential id, and
    /// makes a new one, which finds the queue where it was.
    public var isSignedOut: Bool { hasEnded || player.notices.failure?.outcome == .signedOut }

    private var hasEnded = false

    @ObservationIgnored private let credentials: any CredentialStore
    @ObservationIgnored private let covers: URLCache?
    /// What this device keeps for the account. Signing out removes it.
    @ObservationIgnored public let directory: URL
    /// How long the last changes may take to reach the server.
    private static let patience = Duration.seconds(10)
    /// Lets `patience` pass; tests have their own time.
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void

    /// It has the directory to itself, so the next session of the account waits for `close()`.
    @ObservationIgnored private let store: Task<AccountStore, Never>
    @ObservationIgnored private let lastAnswers: LastAnswers
    @ObservationIgnored private let coverSource: CoverSource
    @ObservationIgnored private let connection: Connection
    @ObservationIgnored private let controls: any MediaControls
    @ObservationIgnored let restoring: Task<Void, Never>
    @ObservationIgnored private var watchingNetwork: Task<Void, Never>?
    @ObservationIgnored private var followingEvents: Task<Void, Never>?
    @ObservationIgnored private var mayHaveMissedEvents = false
    @ObservationIgnored private var hadNoNetwork = false
    @ObservationIgnored private var isClosed = false

    /// Brings back the queue from last time, paused.
    /// - Parameters:
    ///   - credentials: Where the credential is stored. Signing out removes it there.
    ///   - settings: What the listener chose last time.
    ///   - storage: Keeps the queue and the database, in a directory for each account.
    ///   - caches: Keeps covers, likewise.
    ///   - usesCellular: Whether downloads may use a cellular network. `downloads` takes changes.
    ///   - placeholder: Asked when an entry has no cover, or one that cannot be loaded.
    public convenience init(
        _ credential: Credential,
        in credentials: any CredentialStore,
        settings: PlayerSettings = PlayerSettings(),
        storage: URL = AccountSession.storage,
        caches: URL = .cachesDirectory.appending(path: "Rainy"),
        usesCellular: Bool = false,
        placeholder: @escaping Placeholder = { _ in nil }
    ) {
        let name = credential.id.uuidString
        let covers = URLCache(
            memoryCapacity: 16 << 20, diskCapacity: 256 << 20, directory: caches.appending(path: name)
        )
        let client = APIClient(credential, coverCache: covers)
        let directory = storage.appending(path: name)
        let store = Task { await AccountStore.open(in: directory) }
        let source = CoverSource(client: client, store: store)
        self.init(
            client, in: credentials, settings: settings, directory: directory, openStore: { _ in await store.value },
            covers: covers, usesCellular: usesCellular,
            engine: QueuePlayerEngine(locate: client.address(of:)),
            controls: SystemMediaControls(
                loadCover: { try? await source.picture($0, size: $1) }, placeholder: placeholder
            )
        )
    }

    /// Where the app keeps the directories of its accounts.
    public nonisolated static var storage: URL { .applicationSupportDirectory.appending(path: "Rainy") }

    /// Removes what is left of an account that signed out just before the app ended. Call it when the app starts.
    public nonisolated static func finishRemovals(in storage: URL = storage) async {
        await AccountStore.finishRemovals(in: storage)
    }

    init(
        _ client: APIClient,
        in credentials: any CredentialStore,
        settings: PlayerSettings = PlayerSettings(),
        directory: URL,
        archive: (any QueueArchive)? = nil,
        openStore: @escaping @Sendable (URL) async -> AccountStore = { await .open(in: $0) },
        covers: URLCache? = nil,
        usesCellular: Bool = false,
        engine: any AudioEngine,
        controls: any MediaControls,
        freeByteCount: @escaping @MainActor (AccountStore) -> Int64? = { $0.freeByteCount },
        now: @escaping () -> Date = { .now },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.client = client
        self.credentials = credentials
        self.covers = covers
        self.directory = directory
        self.sleep = sleep
        let store = Task { await openStore(directory) }
        self.store = store
        lastAnswers = LastAnswers(in: store)
        coverSource = CoverSource(client: client, store: store)
        let outbox = Outbox(client, store: store, now: now, sleep: sleep)
        self.outbox = outbox
        let downloads = Downloads(
            client, store: store, outbox: outbox, usesCellular: usesCellular, canPlay: engine.canPlay,
            freeByteCount: freeByteCount, now: now, sleep: sleep
        )
        self.downloads = downloads
        let connection = Connection(outbox: outbox, downloads: downloads)
        self.connection = connection
        self.controls = controls
        let player = PlayerStore(
            engine: engine,
            controls: controls,
            services: AccountServices(client: client, outbox: outbox, downloads: downloads, connection: connection),
            archive: archive ?? QueueFileArchive(directory: directory),
            settings: settings
        )
        self.player = player
        connection.player = player
        restoring = Task {
            // The queue is chosen from what is on the device, so that has to be known first.
            await downloads.open()
            await player.restore()
        }
        watchingNetwork = Task { [weak self] in
            for await path in NWPathMonitor() {
                self?.networkChanged(
                    isAvailable: path.status == .satisfied, isMetered: path.isExpensive || path.isConstrained
                )
            }
        }
        outbox.onAnswer = { [weak self] in self?.hear($1, to: $0) }
        outbox.onSignedOut = { [weak self] in self?.serverEndedSession() }
        downloads.levelsLoudness = { [weak player] in player.map { $0.settings.replayGain != .off } ?? false }
        downloads.onAnswer = { [weak connection] in connection?.serverAnswered() }
        downloads.onSignedOut = { [weak self] in self?.serverEndedSession() }
    }

    isolated deinit { stopWatching() }

    private func stopWatching() {
        isClosed = true
        watchingNetwork?.cancel()
        followingEvents?.cancel()
        followingEvents = nil
        downloads.cancel()
    }

    /// The first state counts as well: the app may start without a network.
    func networkChanged(isAvailable: Bool, isMetered: Bool = false) {
        player.networkChanged(isAvailable: isAvailable, isMetered: isMetered)
        guard isAvailable else { return hadNoNetwork = true }
        outbox.wake()
        downloads.wake()
        guard hadNoNetwork else { return }
        hadNoNetwork = false
        // The next try of the stream may be half a minute away, and what is on the screen waits for it.
        guard let following = followingEvents else { return }
        following.cancel()
        followEvents()
        libraryChanged()
    }

    // MARK: - What the app does

    /// Sends a request for a screen. When the server answers that the session is over, `isSignedOut` tells everybody.
    /// - Parameter request: Keeps the answer on this device as the last one to this request, which is the same one or
    ///   means the same. Without it, nothing is kept.
    public func send<Response>(
        _ endpoint: Endpoint<Response>, keptAs request: Endpoint<Response>? = nil
    ) async throws(APIError) -> Response {
        let asked = outbox.answers
        do {
            let (answer, data) = try await client.load(endpoint)
            connection.serverAnswered()
            if let request { lastAnswers.keep(data, to: request, isPinned: downloads.has(answer)) }
            downloads.notice(answer)
            if let bookmarks = answer as? [Bookmark] { outbox.learn(bookmarks, about: [], asked: asked) }
            return answer
        } catch {
            if error.isSignedOut { serverEndedSession() }
            if let request, error.isRefusal { lastAnswers.remove(request) }
            throw error
        }
    }

    /// What the server said to a request the last time, if it was kept. It is old: only a screen that has nothing newer
    /// shows it, and nothing is learned from it.
    public func lastAnswer<Response>(to request: Endpoint<Response>) async -> Response? {
        await lastAnswers.answer(to: request)
    }

    /// The data of a picture that is about as large as `size` pixels, or larger.
    public func cover(_ coverArt: String, size: Int) async throws(APIError) -> Data {
        try await coverSource.picture(coverArt, size: size)
    }

    /// `placeholder` gives other pictures than before, or none.
    public func placeholdersChanged() { (controls as? SystemMediaControls)?.placeholdersChanged() }

    /// The app is in front, after its start or again.
    public func enterForeground() {
        player.checkConnection()
        outbox.wake()
        downloads.endRest()
        downloads.wake()
        guard followingEvents == nil, !hasEnded, !isClosed else { return }
        if mayHaveMissedEvents { libraryChanged() }
        mayHaveMissedEvents = false
        followEvents()
    }

    private func followEvents() {
        followingEvents = Task { [weak self, client] in
            for await event in client.events() { self?.receive(event) }
        }
    }

    /// The app leaves the front. Returns when everything is saved, or after 10 seconds: the system does not let the app
    /// run much longer. What the server does not have by then is sent when the app runs again.
    public func enterBackground() async {
        // The system would cut the connection. Music in the background does not need it.
        followingEvents?.cancel()
        followingEvents = nil
        mayHaveMissedEvents = true
        await wait { [player, outbox] in
            await player.enterBackground()
            await outbox.flush()
        }
    }

    /// Stops, and saves everything. The account stays signed in. After this, another session can open its directory.
    public func close() async {
        stopWatching()
        await wait { [player, outbox] in
            await player.close()
            await outbox.flush()
        }
        await downloads.close()
        await outbox.stop()
        await lastAnswers.close()
        await store.value.close()
    }

    /// Signs out here and on the server, and removes what this device keeps for the account. When its credential cannot
    /// be removed, everything stays as it was.
    /// - Returns: False when the server did not hear of it. Its session then lasts until nobody has used it for long
    ///   enough.
    @discardableResult
    public func signOut() async throws(CredentialStoreError) -> Bool {
        try credentials.remove(client.credential.id)
        stopWatching()
        // Saving and sending may take long, and when the app ends meanwhile, nobody else knows of the directory.
        await store.value.markForRemoval()
        await wait { [player, outbox] in
            await player.signOut()
            await outbox.flush()
        }
        await downloads.close()
        await outbox.stop()
        await lastAnswers.close()
        let isOver = await endServerSession()
        covers?.removeAllCachedResponses()
        await store.value.remove()
        return isOver
    }

    // MARK: -

    private func receive(_ event: ServerEvent) {
        switch event {
        case .library: libraryChanged()
        case .nowPlaying(let entries): listeners = entries
        case .reconnected:
            libraryChanged()
            player.checkConnection()
            outbox.wake()
            downloads.wake()
        case .signedOut: serverEndedSession()
        }
    }

    private func libraryChanged() {
        libraryVersion += 1
        downloads.libraryChanged()
    }

    private func hear(_ answer: Outbox.Answer, to change: Change.Content) {
        connection.serverAnswered()
        if case .star(Track.annotationType, _, _) = change { downloads.favoritesChanged() }
        switch (change, answer) {
        case (.play, .taken): note(.play)
        case (.position, .taken): note(.position)
        case (.star(let type, let id, let isOn), .taken):
            if type == Track.annotationType { updateQueue(Track.ID(id), isStarred: isOn) }
            onStarAnswer(StarAnswer(type: type, id: id, isOn: isOn, refusal: nil))
        case (.star(let type, let id, let isOn), .refused(let error)):
            onStarAnswer(StarAnswer(type: type, id: id, isOn: isOn, refusal: error))
        case (_, .refused), (_, .outdated): break
        }
    }

    /// Nobody sees a page in the background, where an episode plays for hours.
    func note(_ change: ListeningProgress.Change) {
        if followingEvents != nil { progress.note(change) }
    }

    /// The queue is kept on the device with its songs' details.
    private func updateQueue(_ id: Track.ID, isStarred: Bool) {
        Task { [player, restoring] in
            await restoring.value
            guard var track = player.queue.lazy.compactMap(\.track).first(where: { $0.id == id }) else { return }
            track.starredAt = isStarred ? track.starredAt ?? .now : nil
            player.update([track])
        }
    }

    private func serverEndedSession() {
        guard !isClosed else { return }
        hasEnded = true
        outbox.waitForSignIn()
        downloads.waitForSignIn()
        player.pause()
    }

    private func endServerSession() async -> Bool {
        // Nobody signs in to a demo server.
        guard client.credential.token != nil else { return true }
        do {
            try await client.send(.logout, within: Self.patience)
            return true
        } catch {
            return error.isSignedOut
        }
    }

    /// Nobody wants to look at a spinner because the server is away. What takes longer goes on by itself.
    private func wait(_ work: @escaping @MainActor () async -> Void) async {
        let (done, finish) = AsyncStream<Never>.makeStream()
        Task {
            await work()
            finish.finish()
        }
        let alarm = Task { [sleep] in
            try? await sleep(Self.patience)
            finish.finish()
        }
        for await _ in done {}
        alarm.cancel()
    }
}

extension APIClient {
    /// Only the server gets the session. A station's address is anybody's.
    func address(of source: PlaybackSource) -> StreamAddress {
        switch source {
        case .original(let track):
            StreamAddress(url: streamURL(for: track), cookies: playbackCookies)
        case .transcode(let track, let transcode, let start):
            StreamAddress(
                url: streamURL(for: track, as: transcode.format, bitrate: transcode.bitrate, from: start),
                cookies: playbackCookies
            )
        case .file(let url), .radio(let url):
            StreamAddress(url: url)
        }
    }
}
