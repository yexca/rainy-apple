import Foundation
import Observation
import RainyAPI
import RainyModel
import RainyStore

/// What the listener did here and the server was not told yet: plays, stars, and positions in episodes.
///
/// A change is written to the device first, which is all that anybody waits for, and sent from there. What is shown is
/// what the server has, with these changes on top. The rules are in `docs/offline.md`.
@MainActor @Observable
public final class Outbox {
    enum Answer: Equatable {
        case taken
        /// Something newer was there already.
        case outdated
        /// The server will not take it later either.
        case refused(APIError)
    }

    /// In the order they happened. The one that is on its way is still among them.
    private(set) var changes: [Change] = [] {
        didSet { waiting = Waiting(changes) }
    }

    private var waiting = Waiting([])
    /// What the server has since it was asked last, as far as this device knows. Each has its number in `answers`.
    private var positions: [Track.ID: (milliseconds: Int64?, number: Int)] = [:]
    private var plays: [Track.ID: Int] = [:]
    private var stars: [Waiting.Star: (isOn: Bool, number: Int)] = [:]

    /// Counts what became known of the server here. Remember it before a request, to tell what the answer lacks.
    @ObservationIgnored public private(set) var answers = 0

    /// Hears what became of a change.
    @ObservationIgnored var onAnswer: (Change.Content, Answer) -> Void = { _, _ in }
    /// Hears that the session is over.
    @ObservationIgnored var onSignedOut: () -> Void = {}

    @ObservationIgnored private let client: APIClient
    @ObservationIgnored private let store: Task<AccountStore, Never>
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void

    /// The last thing that was given to the database. One waits for the other, because their order matters.
    @ObservationIgnored private var writing: Task<Bool, Never>?
    /// Changes the database did not take. They are sent all the same, and lost when the app ends before.
    @ObservationIgnored private var unsaved: Set<Change.ID> = []
    /// Changes with an answer that the database still has. The next start of the app would send them again.
    @ObservationIgnored private var answered: [Change] = []
    /// The positions that were sent from here, whether or not an answer came. Each can be the last one that arrived.
    @ObservationIgnored private var sentPositions: [Track.ID: Set<Int64>] = [:]
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var isSignedOut = false
    @ObservationIgnored private var isStopped = false

    @ObservationIgnored private var delivery: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?
    /// Tries in a row that nobody answered.
    @ObservationIgnored private var failures = 0

    /// For each request.
    private static let limit = Duration.seconds(8)
    /// After a try that nobody answered. The last one is for all that follow.
    private static let pauses: [Duration] = [2, 8, 30, 120, 300].map { .seconds($0) }
    /// A position that is older is compared with the server's before it is sent.
    private static let fresh: TimeInterval = 60

    init(
        _ client: APIClient, store: Task<AccountStore, Never>, now: @escaping () -> Date,
        sleep: @escaping @Sendable (Duration) async throws -> Void
    ) {
        self.client = client
        self.store = store
        self.now = now
        self.sleep = sleep
        writing = Task { [weak self] in
            let left = try? await store.value.changes()
            self?.takeUp(left ?? [])
            return left != nil
        }
    }

    /// Returns when the changes from last time are known.
    func load() async { if !isLoaded { _ = await writing?.value } }

    private func takeUp(_ left: [Change]) {
        changes = left.filter { old in !changes.contains { $0.replaces(old) } } + changes
        isLoaded = true
        deliver()
    }

    // MARK: Changes

    /// Returns when it is written down. A demo server takes no changes, so none are kept for it.
    func add(_ content: Change.Content, at date: Date? = nil) async {
        guard client.credential.token != nil, !isStopped else { return }
        let change = Change(content, at: date ?? now())
        changes.removeAll(where: change.replaces)
        changes.append(change)
        if await !write({ try await $0.add(change) }) { unsaved.insert(change.id) }
        deliver()
    }

    /// Adds something to the favorites, or removes it.
    public func setStar<Item: Annotatable>(_ item: EntityID<Item>, _ isOn: Bool) async {
        await add(.star(type: Item.annotationType, id: item.rawValue, isOn: isOn))
    }

    /// - Returns: Whether the database took it.
    @discardableResult
    private func write(_ work: @escaping @Sendable (AccountStore) async throws -> Void) async -> Bool {
        await enqueue(work).value
    }

    @discardableResult
    private func enqueue(_ work: @escaping @Sendable (AccountStore) async throws -> Void) -> Task<Bool, Never> {
        let task = Task { [store, writing] in
            _ = await writing?.value
            do { try await work(store.value) } catch { return false }
            return true
        }
        writing = task
        return task
    }

    // MARK: Delivery

    /// The server may be there again.
    func wake() {
        failures = 0
        deliver()
    }

    /// Tries once to send everything. Returns when that is done or did not work.
    func flush() async {
        await load()
        wake()
        while let delivery { await delivery.value }
    }

    /// Takes nothing and sends nothing any more. What is left stays in the database.
    func stop() async {
        isStopped = true
        retry?.cancel()
        delivery?.cancel()
        await delivery?.value
        await putAnsweredAway()
        _ = await writing?.value
    }

    /// The session is over. What happens after that is for the next one to send.
    func waitForSignIn() {
        isSignedOut = true
        retry?.cancel()
    }

    private func deliver() {
        guard isLoaded, !isSignedOut, !isStopped, delivery == nil, !changes.isEmpty || !answered.isEmpty
        else { return }
        retry?.cancel()
        delivery = Task {
            let isDone = await sendAll()
            delivery = nil
            // One may have come while the last one was put away.
            if isDone { deliver() } else { tryAgainLater() }
        }
    }

    private func tryAgainLater() {
        guard !isSignedOut, !isStopped else { return }
        let pause = Self.pauses[min(failures, Self.pauses.count - 1)]
        failures += 1
        retry = Task { [weak self, sleep] in
            guard (try? await sleep(pause)) != nil, !Task.isCancelled else { return }
            self?.deliver()
        }
    }

    /// - Returns: False when something is left to do: the server is away, or the disk is full.
    private func sendAll() async -> Bool {
        await putAnsweredAway()
        // What waits for room on the disk is in nobody's way.
        var held: Set<Change.ID> = []
        while !isSignedOut, !isStopped, let change = changes.first(where: { !held.contains($0.id) }) {
            switch await send(change) {
            case .away: return false
            case .held: held.insert(change.id)
            case .answered(let answer):
                failures = 0
                // The listener may have changed it once more in the meantime. Then the newer one says how it ends.
                let isLatest = changes.contains { $0.id == change.id }
                changes.removeAll { $0.id == change.id }
                if isLatest || answer == .taken { onAnswer(change.content, answer) }
                answered.append(change)
                await putAnsweredAway()
            }
        }
        return held.isEmpty && answered.isEmpty
    }

    /// Only the delivery does this, and `stop()` after it.
    private func putAnsweredAway() async {
        guard !answered.isEmpty else { return }
        let done = answered.map { old in (change: old, newer: changes.first { $0.replaces(old) }?.id) }
        let isDone = await write { store in
            for (change, newer) in done { try await store.remove(change, keeping: newer) }
        }
        if isDone { answered = [] }
    }

    private enum Outcome {
        case answered(Answer)
        case away
        /// It cannot be written down that it is being sent.
        case held
    }

    private func send(_ change: Change) async -> Outcome {
        do throws(APIError) {
            if let answer = try await answerFromBefore(to: change) { return .answered(answer) }
            // Without this, a play that arrived just before the app ended would be sent again.
            guard await noteAttempt(of: change) else { return .held }
            switch change.content {
            case .play(let track):
                let name = AccountServices.name
                try await client.send(.scrobble(track, startedAt: change.occurredAt, player: name), within: Self.limit)
                note(playOf: track)
            case .star(let type, let id, let isOn):
                try await client.send(.star(type: type, [id], isOn), within: Self.limit)
                note(isOn, for: Waiting.Star(type: type, id: id))
            case .position(let track, let milliseconds?):
                sentPositions[track, default: []].insert(milliseconds)
                _ = try await client.send(.setBookmark(track, positionMs: milliseconds), within: Self.limit)
                note(milliseconds, in: track)
            case .position(let track, nil):
                try await client.send(.removeBookmark(track), within: Self.limit)
                note(nil, in: track)
            }
            return .answered(.taken)
        } catch {
            switch error {
            case .canceled, .unreachable, .invalidAnswer, .server(status: 429, _, _), .server(status: 500..., _, _):
                return .away
            case .server(status: 401, _, _):
                waitForSignIn()
                onSignedOut()
                return .away
            case .server:
                return .answered(.refused(error))
            }
        }
    }

    /// What the server has already makes sending a change needless, or wrong.
    private func answerFromBefore(to change: Change) async throws(APIError) -> Answer? {
        switch change.content {
        case .play(let track):
            // Only the answer may have been lost, and a play that is sent twice counts twice.
            guard change.attemptedAt != nil else { return nil }
            let history = Endpoint.listeningHistory(from: change.occurredAt, to: change.occurredAt + 1)
            let plays = try await client.send(history, within: Self.limit).items
            guard plays.contains(where: { $0.trackId == track }) else { return nil }
            note(playOf: track)
            return .taken
        case .position(let track, let milliseconds):
            // Another device may have gone on in the meantime. While this one plays, it is right.
            guard now().timeIntervalSince(change.occurredAt) > Self.fresh else { return nil }
            let bookmarks = try await client.send(.bookmarks(of: [track]), within: Self.limit)
            guard let bookmark = bookmarks.first(where: { $0.trackId == track }), let date = bookmark.updatedAt,
                  date > change.occurredAt
            else { return nil }
            // One that was sent from here may have arrived late, or the server's clock is ahead.
            let isOwn = sentPositions[track]?.contains(bookmark.positionMs) == true
            guard bookmark.positionMs == milliseconds || !isOwn else { return nil }
            note(bookmark.positionMs, in: track)
            // The listener may have gone on here in the meantime.
            if changes.contains(where: { $0.id == change.id }) { keep([track: bookmark.positionMs]) }
            return bookmark.positionMs == milliseconds ? .taken : .outdated
        case .star:
            return nil
        }
    }

    /// - Returns: Whether the change can be sent. With a full disk, only what does no harm twice is.
    private func noteAttempt(of change: Change) async -> Bool {
        let date = now()
        if let index = changes.firstIndex(where: { $0.id == change.id }) { changes[index].attemptedAt = date }
        let isNoted = await write { try await $0.noteAttempt(of: change.id, at: date) }
        guard case .play = change.content else { return true }
        return isNoted || unsaved.contains(change.id)
    }

    // MARK: What the server has

    /// The server told where the listener is in episodes. Those that are downloaded need it when it is away.
    /// - Parameters:
    ///   - episodes: Those that were asked for. One without a bookmark has no position.
    ///   - asked: What `answers` was before the request. What happened here since then is newer.
    func learn(_ bookmarks: [Bookmark], about episodes: [Track.ID], asked: Int) {
        var positions = Dictionary(episodes.map { ($0, Int64?.none) }) { first, _ in first }
        for bookmark in bookmarks { positions.updateValue(bookmark.positionMs, forKey: bookmark.trackId) }
        keep(positions.filter { position(in: $0.key, since: asked) == nil })
    }

    /// In the order of the changes, which are written down with their positions.
    private func keep(_ positions: [Track.ID: Int64?]) {
        guard !positions.isEmpty else { return }
        enqueue { try await $0.savePositions(positions) }
    }

    /// Where the listener is in a downloaded episode, in seconds, as far as this device knows: nil when it does not,
    /// `.some(nil)` when there is no position.
    func lastPosition(in track: Track.ID) async -> TimeInterval?? {
        if let position = position(in: track, since: 0) { return position }
        // It may be about to be written.
        _ = await writing?.value
        let kept = try? await store.value.position(in: track)
        return kept.map(Self.seconds)
    }

    private func note(playOf track: Track.ID) {
        answers += 1
        plays[track] = answers
    }

    private func note(_ milliseconds: Int64?, in track: Track.ID) {
        answers += 1
        positions[track] = (milliseconds, answers)
    }

    private func note(_ isOn: Bool, for star: Waiting.Star) {
        answers += 1
        stars[star] = (isOn, answers)
    }
}

// MARK: - What screens show

/// The changes by what they are about.
private struct Waiting {
    struct Star: Hashable {
        let type: String
        let id: String
    }

    var stars: [Star: Bool] = [:]
    var positions: [Track.ID: Int64?] = [:]
    var plays: Set<Track.ID> = []

    init(_ changes: [Change]) {
        for change in changes {
            switch change.content {
            case .play(let track): plays.insert(track)
            case .star(let type, let id, let isOn): stars[Star(type: type, id: id)] = isOn
            case .position(let track, let milliseconds): positions.updateValue(milliseconds, forKey: track)
            }
        }
    }
}

extension Outbox {
    /// Whether the listener starred an item; nil when the server knows about it.
    public func star(type: String, id: String) -> Bool? { waiting.stars[Waiting.Star(type: type, id: id)] }

    /// What the listener starred or not of a kind of items, and an answer from when `answers` had this number does not
    /// tell.
    func stars(ofType type: String, since number: Int) -> [String: Bool] {
        var stars: [String: Bool] = [:]
        for (star, known) in self.stars where star.type == type && known.number > number { stars[star.id] = known.isOn }
        for (star, isOn) in waiting.stars where star.type == type { stars[star.id] = isOn }
        return stars
    }

    /// Where the listener stopped in an episode, in seconds: nil when the server knows about it, `.some(nil)` when they
    /// are done with it.
    func position(in track: Track.ID) -> TimeInterval?? { waiting.positions[track].map(Self.seconds) }

    /// Likewise, for somebody who has an answer of the server from when `answers` had this number.
    public func position(in track: Track.ID, since number: Int) -> TimeInterval?? {
        if let position = position(in: track) { return position }
        guard let known = positions[track], known.number > number else { return nil }
        return .some(Self.seconds(known.milliseconds))
    }

    /// Whether the listener played a track, and an answer from when `answers` had this number does not tell.
    public func hasPlay(of track: Track.ID, since number: Int) -> Bool {
        waiting.plays.contains(track) || plays[track, default: 0] > number
    }

    private static func seconds(_ milliseconds: Int64?) -> TimeInterval? {
        milliseconds.map { TimeInterval($0) / 1000 }
    }
}
