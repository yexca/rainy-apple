import Foundation
import RainyAPI
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyPlayer
@testable import RainyScreens

/// The system's task that lets downloads go on when the listener leaves the app.
@Suite(.ownDirectory)
@MainActor
struct ContinuedDownloadsTests {
    private let rainy: FakeRainy
    private let time = ManualTime()
    private let task = StubTask()
    private let continued: ContinuedDownloads
    private let album = DownloadItem.album(Album(id: "a1"))

    init() async throws {
        rainy = try await FakeRainy()
        rainy.change {
            $0.albums = [FakeRainy.album("a1", ["s1", "s2"]), FakeRainy.album("a2", ["n1", "n2", "n3"])]
        }
        continued = ContinuedDownloads(task, now: { [time] in time.now }, sleep: time.sleep)
        continued.isInFront = true
    }

    private func signIn() async throws -> Account {
        let account = try await Account.signedIn(to: rainy, time: time)
        account.onDownloadRequest = { [weak account, continued] in
            if let account { continued.request(for: account) }
        }
        try await until { account.session.downloads.canDownload }
        return account
    }

    private func finish(_ account: Account) async throws {
        try await until("the downloads") {
            !account.session.downloads.collections.isEmpty && !account.session.downloads.isUnderWay
        }
    }

    private func isPartlyThere(_ ids: [Track.ID], _ account: Account) -> Bool {
        ids.allSatisfy { account.session.downloads.song($0)?.progress ?? 0 > 0.3 }
    }

    /// The first bytes of both songs of the album are here, and the task knows it.
    private func halfway() async throws -> (Account, AsyncStream<Never>.Continuation) {
        let open = rainy.hold(["s1", "s2"])
        let account = try await signIn()
        account.perform(.download, on: album)
        try await until { task.shown.last?.completedUnitCount ?? 0 > 300_000_000 }
        return (account, open)
    }

    private func ranges(of track: Track.ID) -> [String] {
        rainy.server.requests.filter { $0.path == "/api/download/\(track)" }.map { $0.headers["range"] ?? "" }
    }

    // MARK: When there is one

    @Test func aDownloadHasATaskUntilEverythingIsHere() async throws {
        let account = try await signIn()
        account.perform(.download, on: album)
        try await finish(account)
        try await until { !task.ends.isEmpty }
        #expect(task.requests == [DownloadReport()], "The server did not tell yet which songs there are")
        #expect(task.ends == [true])
        #expect(task.shown.last?.completedUnitCount == DownloadReport.unitCount)
        #expect(task.shown.contains { $0.status == .song(1, of: 2) })
        #expect(task.isOrderly)
    }

    @Test func onlyWhatTheListenerDoesIsAReason() async throws {
        rainy.change { $0.music.files = ["s2": Data("noise".utf8)] }
        let account = try await signIn()
        account.perform(.download, on: album)
        try await until { task.ends.count == 1 }

        // The app keeps up with the server, and goes on by itself.
        rainy.change { $0.albums[0] = FakeRainy.album("a1", ["s1", "s2", "s3"]) }
        time.pass(900)
        account.session.downloads.libraryChanged()
        try await until { account.downloadedCount == 2 }
        account.session.enterForeground()
        account.session.networkChanged(isAvailable: true)
        account.perform(.stop, on: album)
        #expect(task.requests.count == 1)

        account.perform(.resume, on: album)
        try await until { task.ends.count == 2 }
        account.perform(.retry, on: album)
        try await until { task.ends.count == 3 }
        account.retryDownloads()
        try await until { task.ends.count == 4 }
        account.perform(.remove, on: album)
        #expect(task.requests.count == 4)
        #expect(task.ends.allSatisfy { $0 })
        #expect(task.isOrderly)
    }

    @Test func withNothingToDoThereIsNone() async throws {
        let account = try await signIn()
        account.retryDownloads()
        #expect(account.downloadActivity == nil)
        rainy.change { $0.music.mayDownload = false }
        time.pass(900)
        account.session.downloads.libraryChanged()
        try await until { !account.session.downloads.canDownload }
        account.perform(.download, on: album)
        await Task.yield()
        #expect(task.requests.isEmpty)
    }

    @Test func anotherDownloadGivesTheSameTaskMoreToDo() async throws {
        let (account, open) = try await halfway()
        account.perform(.download, on: .album(Album(id: "a2")))
        try await until { task.shown.last?.status == .song(1, of: 5) }
        open.finish()
        try await finish(account)
        try await until { !task.ends.isEmpty }
        #expect(task.requests.count == 1)
        #expect(task.ends == [true])
        #expect(task.isOrderly)
    }

    // MARK: When the system gives none

    @Test func withoutATaskTheDownloadsAreAsAlways() async throws {
        task.answer = .refuses
        let account = try await signIn()
        account.perform(.download, on: album)
        try await finish(account)
        #expect(account.downloadedCount == 2)
        #expect(account.notice == nil)
        #expect(task.shown.isEmpty && task.ends.isEmpty)
        // The next one may work.
        task.answer = .starts
        account.perform(.download, on: .album(Album(id: "a2")))
        try await until { !task.ends.isEmpty }
        #expect(task.requests.count == 2)
    }

    /// An older system does not always say that there is none.
    @Test func aTaskThatNeverStartsIsAskedForAgain() async throws {
        task.answer = .stays
        let open = rainy.hold(["s1", "s2"])
        let account = try await signIn()
        account.perform(.download, on: album)
        try await until { task.requests.count == 1 }
        time.pass(10)
        account.perform(.download, on: .album(Album(id: "a2")))
        await Task.yield()
        #expect(task.requests.count == 1, "It may still come")
        time.pass(1)
        account.retryDownloads()
        try await until { task.requests.count == 2 }
        open.finish()
        try await finish(account)
        #expect(task.shown.isEmpty)

        // One that comes when everything is done has nothing to do.
        task.start()
        try await until { !task.ends.isEmpty }
        #expect(task.ends == [true])
    }

    // MARK: How far it is

    /// The system takes the task away when nothing moves.
    @Test func everyPieceCounts() async throws {
        let (account, open) = try await halfway()
        defer { open.finish() }
        let song = try #require(account.session.downloads.song("s1"))
        for count in stride(from: Int64(10_100), through: 30_000, by: 1990) {
            let before = task.shown.count
            song.show(count)
            try await until { task.shown.count > before }
        }
        #expect(task.isOrderly)
        #expect(task.shown.last?.status == .song(1, of: 2))
    }

    @Test func aBarWithoutSurprisesIsTheShareOfTheSongs() {
        var progress = ContinuedProgress()
        let isStart = progress.follow(DownloadTally(songCount: 4, endedCount: 0, done: 0))
        #expect(!isStart)
        for done in stride(from: 0.25, to: 4, by: 0.25) {
            let isNew = progress.follow(DownloadTally(songCount: 4, endedCount: Int(done), done: done))
            #expect(isNew)
            #expect(abs(Double(progress.completedUnitCount) / Double(DownloadReport.unitCount) - done / 4) < 0.000_001)
        }
        let isAgain = progress.follow(DownloadTally(songCount: 4, endedCount: 3, done: 3.75))
        #expect(!isAgain, "Nothing came")
    }

    /// Songs are added and removed, files start over, and the count begins again. Whatever comes moves the bar.
    @Test(arguments: 1...50 as ClosedRange<UInt64>)
    func theBarNeverGoesBack(seed: UInt64) {
        var random = SeededGenerator(state: seed)
        var progress = ContinuedProgress()
        var (done, count) = (0.0, 3)
        _ = progress.follow(DownloadTally(songCount: count, endedCount: 0, done: 0))
        for _ in 1...2000 {
            let before = progress.completedUnitCount
            // One piece of 250 KB of a file of 100 MB, among thousands of others.
            var piece = 0.0025
            switch Int.random(in: 0..<20, using: &random) {
            case 0: count += Int.random(in: 1...2000, using: &random)
            case 1: count = max(count / 2, Int(done) + 1)
            case 2: piece = -min(done, 0.9)
            case 3:
                // Everything came, and then there is more.
                (done, count) = (0, 5)
                let isNew = progress.follow(nil) || progress.follow(DownloadTally(songCount: 5, endedCount: 0, done: 0))
                #expect(!isNew)
            default: break
            }
            done = min(done + piece, Double(count))
            let isNew = progress.follow(DownloadTally(songCount: count, endedCount: Int(done), done: done))
            #expect(isNew == (piece > 0))
            #expect(isNew ? progress.completedUnitCount > before : progress.completedUnitCount == before)
        }
        #expect(progress.completedUnitCount < DownloadReport.unitCount)
    }

    // MARK: When the downloads stand still

    @Test(arguments: [DownloadPause.noSpace, .noStorage, .notAllowed, .signedOut])
    func whatOnlyTheListenerCanChangeEndsItAtOnce(pause: DownloadPause) async throws {
        let (account, open) = try await halfway()
        defer { open.finish() }
        account.session.downloads.hold(pause)
        try await until { !task.ends.isEmpty }
        #expect(task.ends == [false])
        try await until { account.session.downloads.running.isEmpty }
        #expect(isPartlyThere(["s1", "s2"], account), "What came stays")
        #expect(account.downloadActivity?.pause == pause)
    }

    /// A phone in a pocket loses its Wi-Fi for a moment, and nobody is there to go on.
    @Test(arguments: [DownloadPause.needsWiFi, .lowDataMode])
    func anotherNetworkHasAMinuteToGoAway(pause: DownloadPause) async throws {
        let (account, open) = try await halfway()
        account.session.downloads.hold(pause)
        try await until { task.shown.last?.status == .waiting }
        time.pass(59)
        try await Task.sleep(for: .milliseconds(20))
        #expect(task.ends.isEmpty)
        account.session.networkChanged(isAvailable: true)
        open.finish()
        try await finish(account)
        try await until { !task.ends.isEmpty }
        #expect(task.ends == [true])
        #expect(ranges(of: "s1") == ["", "bytes=10000-"])
        #expect(task.isOrderly)
    }

    @Test func anotherNetworkThatStaysEndsIt() async throws {
        let (account, open) = try await halfway()
        defer { open.finish() }
        account.session.downloads.hold(.needsWiFi)
        try await until { task.shown.last?.status == .waiting }
        time.pass(60)
        try await until { !task.ends.isEmpty }
        #expect(task.ends == [false])

        // The screen says why nothing comes, so there is no task that says it again.
        account.session.downloads.hold(.needsWiFi)
        continued.request(for: account)
        await Task.yield()
        #expect(task.requests.count == 1)
    }

    @Test func aServerThatIsAwayGetsAMinute() async throws {
        let (account, open) = try await halfway()
        time.pass(50)
        let song = try #require(account.session.downloads.song("s1"))
        let before = task.shown.count
        song.show(20_000)
        try await until { task.shown.count > before }
        rainy.server.isOffline = true
        open.finish()
        try await until { task.shown.last?.status == .waiting }
        #expect(task.ends.isEmpty)

        // The minute begins with the last piece.
        let sleeps = time.pauses.count { $0 == .seconds(50) }
        time.pass(10)
        try await until { time.pauses.count { $0 == .seconds(50) } == sleeps + 1 }
        time.pass(49)
        try await Task.sleep(for: .milliseconds(20))
        #expect(task.ends.isEmpty)
        time.pass(1)
        try await until { !task.ends.isEmpty }
        #expect(task.ends == [false])

        // The downloads go on trying, as they do without a task.
        try await until { account.session.downloads.hasGivenUp }
        rainy.server.isOffline = false
        account.session.downloads.wake()
        try await finish(account)
        #expect(account.downloadedCount == 2)
        #expect(task.requests.count == 1)
    }

    @Test func aServerThatIsBackInTimeChangesNothing() async throws {
        let (account, open) = try await halfway()
        rainy.server.isOffline = true
        open.finish()
        try await until { task.shown.last?.status == .waiting }
        try await until { account.session.downloads.hasGivenUp && time.pauses.contains(.seconds(2)) }
        rainy.server.isOffline = false
        time.pass(2)
        try await finish(account)
        try await until { !task.ends.isEmpty }
        #expect(task.ends == [true])
        #expect(task.isOrderly)
    }

    // MARK: When it is taken away

    /// The listener canceled it on the lock screen, or the system needs the time for something else.
    @Test func inTheBackgroundEverythingStopsUntilTheListenerIsBack() async throws {
        let (account, open) = try await halfway()
        defer { open.finish() }
        continued.isInFront = false
        task.onExpiration()
        try await until { !task.ends.isEmpty }
        #expect(task.ends == [false])
        #expect(account.session.downloads.running.isEmpty, "The app may be suspended right after that")

        // Music may play on, so the app hears of all this.
        let count = rainy.server.requests.count { $0.path.hasPrefix("/api/download/") }
        account.session.networkChanged(isAvailable: false)
        account.session.networkChanged(isAvailable: true)
        _ = try await account.send(.playlists)
        account.session.downloads.libraryChanged()
        time.pass(3600)
        try await Task.sleep(for: .milliseconds(50))
        #expect(rainy.server.requests.count { $0.path.hasPrefix("/api/download/") } == count)
        #expect(account.session.downloads.waitingCount == 2)

        continued.isInFront = true
        account.session.enterForeground()
        try await finish(account)
        #expect(account.downloadedCount == 2)
        #expect(ranges(of: "s1") == ["", "bytes=10000-"])
        #expect(ranges(of: "s2") == ["", "bytes=10000-"])
        #expect(task.requests.count == 1, "Going on by itself is no reason for another one")
    }

    @Test func onTheScreenTheDownloadsNeedNoTask() async throws {
        let (account, open) = try await halfway()
        task.onExpiration()
        #expect(task.ends == [false])
        #expect(account.session.downloads.running.count == 2)
        open.finish()
        try await finish(account)
        #expect(ranges(of: "s1") == [""])
        #expect(ranges(of: "s2") == [""])
        #expect(task.ends == [false])
    }

    // MARK: The Mac

    /// It has no such task. The app only must not be slowed down while something comes.
    @Test func somethingIsBeingDownloadedUnlessItWaits() async throws {
        let open = rainy.hold(["s1", "s2"])
        defer { open.finish() }
        let account = try await signIn()
        #expect(!account.isDownloading)
        account.perform(.download, on: album)
        try await until { isPartlyThere(["s1", "s2"], account) }
        #expect(account.isDownloading)
        account.session.downloads.hold(.needsWiFi)
        try await until { !account.isDownloading }
        #expect(account.downloadActivity?.pause == .needsWiFi)
        account.session.downloads.wake()
        #expect(account.isDownloading)
        try await finish(account)
        #expect(!account.isDownloading)
    }
}

/// Does what a test tells it to, where the app has the system's task.
@MainActor
final class StubTask: ContinuedTask {
    enum Answer { case starts, refuses, stays }

    var onStart: () -> Void = {}
    var onExpiration: () -> Void = {}
    var answer = Answer.starts
    private(set) var isRunning = false
    private(set) var requests: [DownloadReport] = []
    private(set) var shown: [DownloadReport] = []
    /// Whether everything was complete, for each task that ended.
    private(set) var ends: [Bool] = []

    /// Whether the bar went only ahead, for as long as there was one task.
    var isOrderly: Bool {
        zip(shown, shown.dropFirst()).allSatisfy {
            $0.completedUnitCount <= $1.completedUnitCount || $0.completedUnitCount == DownloadReport.unitCount
        }
    }

    func request(_ report: DownloadReport) async -> Bool {
        #expect(!isRunning, "One at a time")
        requests.append(report)
        if answer == .starts { start() }
        return answer != .refuses
    }

    func start() {
        isRunning = true
        onStart()
    }

    func show(_ report: DownloadReport) {
        #expect(isRunning)
        shown.append(report)
    }

    func end(isComplete: Bool) {
        #expect(isRunning)
        isRunning = false
        ends.append(isComplete)
    }
}
