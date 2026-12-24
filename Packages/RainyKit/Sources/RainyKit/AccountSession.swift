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
    public let client: APIClient
    public let player: PlayerStore

    /// Goes up whenever anything in the library may have changed: what was loaded before is out of date.
    public private(set) var libraryVersion = 0
    /// Everybody who listens now. It stands still while the app is in the background.
    public private(set) var listeners: [NowPlayingEntry] = []
    /// Changes when the server took a position in an episode or a play. It stands still while the app is in the
    /// background, and `libraryVersion` goes up when it comes back.
    public private(set) var progress = ListeningProgress()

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
    @ObservationIgnored let restoring: Task<Void, Never>
    @ObservationIgnored private var watchingNetwork: Task<Void, Never>?
    @ObservationIgnored private var followingEvents: Task<Void, Never>?
    @ObservationIgnored private var followingProgress: Task<Void, Never>?
    @ObservationIgnored private var mayHaveMissedEvents = false
    @ObservationIgnored private var isClosed = false

    /// Brings back the queue from last time, paused.
    /// - Parameters:
    ///   - credentials: Where the credential is stored. Signing out removes it there.
    ///   - settings: What the listener chose last time.
    ///   - storage: Keeps the queue and the database, in a directory for each account.
    ///   - caches: Keeps covers, likewise.
    public convenience init(
        _ credential: Credential,
        in credentials: any CredentialStore,
        settings: PlayerSettings = PlayerSettings(),
        storage: URL = AccountSession.storage,
        caches: URL = .cachesDirectory.appending(path: "Rainy")
    ) {
        let name = credential.id.uuidString
        let covers = URLCache(
            memoryCapacity: 16 << 20, diskCapacity: 256 << 20, directory: caches.appending(path: name)
        )
        let client = APIClient(credential, coverCache: covers)
        self.init(
            client, in: credentials, settings: settings, directory: storage.appending(path: name), covers: covers,
            engine: QueuePlayerEngine(locate: client.address(of:)),
            controls: SystemMediaControls { cover, size in try? await client.cover(cover, size: size) }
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
        engine: any AudioEngine,
        controls: any MediaControls,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.client = client
        self.credentials = credentials
        self.covers = covers
        self.directory = directory
        self.sleep = sleep
        let (progress, listener) = AsyncStream<ListeningProgress.Change>.makeStream()
        let player = PlayerStore(
            engine: engine,
            controls: controls,
            services: AccountServices(client: client) { listener.yield($0) },
            archive: archive ?? QueueFileArchive(directory: directory),
            settings: settings
        )
        self.player = player
        let store = Task { await openStore(directory) }
        self.store = store
        restoring = Task {
            // The queue is chosen from what is on the device, so that has to be known first.
            _ = await store.value
            await player.restore()
        }
        watchingNetwork = Task { [weak player] in
            for await path in NWPathMonitor() where path.status == .satisfied { player?.checkConnection() }
        }
        followingProgress = Task { [weak self] in
            for await change in progress { self?.note(change) }
        }
    }

    isolated deinit { stopWatching() }

    private func stopWatching() {
        isClosed = true
        watchingNetwork?.cancel()
        followingProgress?.cancel()
        followingEvents?.cancel()
        followingEvents = nil
    }

    // MARK: - What the app does

    /// Sends a request for a screen. When the server answers that the session is over, `isSignedOut` tells everybody.
    public func send<Response>(_ endpoint: Endpoint<Response>) async throws(APIError) -> Response {
        do {
            return try await client.send(endpoint)
        } catch {
            if error.isSignedOut { serverEndedSession() }
            throw error
        }
    }

    /// The app is in front, after its start or again.
    public func enterForeground() {
        player.checkConnection()
        guard followingEvents == nil, !hasEnded, !isClosed else { return }
        if mayHaveMissedEvents { libraryVersion += 1 }
        mayHaveMissedEvents = false
        followingEvents = Task { [weak self, client] in
            for await event in client.events() { self?.receive(event) }
        }
    }

    /// The app leaves the front. Returns when everything is saved. Without a connection that can take longer than the
    /// system lets the app run; the rest is sent when it runs again.
    public func enterBackground() async {
        // The system would cut the connection. Music in the background does not need it.
        followingEvents?.cancel()
        followingEvents = nil
        mayHaveMissedEvents = true
        await player.enterBackground()
    }

    /// Stops, and saves everything. The account stays signed in. After this, another session can open its directory.
    public func close() async {
        stopWatching()
        await wait(for: player.close)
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
        await wait(for: player.signOut)
        let isOver = await endServerSession()
        covers?.removeAllCachedResponses()
        await store.value.remove()
        return isOver
    }

    // MARK: -

    private func receive(_ event: ServerEvent) {
        switch event {
        case .library: libraryVersion += 1
        case .nowPlaying(let entries): listeners = entries
        case .reconnected:
            libraryVersion += 1
            player.checkConnection()
        case .signedOut: serverEndedSession()
        }
    }

    /// Nobody sees a page in the background, where an episode plays for hours.
    func note(_ change: ListeningProgress.Change) {
        if followingEvents != nil { progress.note(change) }
    }

    private func serverEndedSession() {
        guard !isClosed else { return }
        hasEnded = true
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
    private func wait(for work: @escaping @MainActor () async -> Void) async {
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
