import Foundation
import Observation
import RainyKit

/// What the system shows of the downloads while the app is not on the screen. Everybody who sees the lock screen can
/// read it, so it has numbers and no names. The app words it.
public struct DownloadReport: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        /// There is no connection to the server that may be used, or it did not tell yet which songs there are.
        case waiting
        /// Which song comes, counted from 1, and how many there are.
        case song(Int, of: Int)
    }

    /// So many that every piece of a file changes `completedUnitCount`, also in a list of thousands of songs.
    public static let unitCount: Int64 = 1_000_000_000

    /// How much of `unitCount` is done. It never gets less.
    public internal(set) var completedUnitCount: Int64 = 0
    public internal(set) var status = Status.waiting
}

/// The system's task that lets the downloads go on when the listener leaves the app. There is one at a time. Only the
/// app can bring it, because not every platform has one.
@MainActor
public protocol ContinuedTask: AnyObject {
    /// Hears that the system runs the task that was asked for.
    var onStart: () -> Void { get set }
    /// Hears that the task has to end now. The system wants that, or the listener, who can cancel it on the lock
    /// screen: it does not tell which. `end` has to follow within a few seconds.
    var onExpiration: () -> Void { get set }

    /// Asks for a task that runs at once or not at all.
    /// - Returns: False when it is certain that there will be none.
    func request(_ report: DownloadReport) async -> Bool
    func show(_ report: DownloadReport)
    func end(isComplete: Bool)
}

/// Decides when there is such a task, what it shows, and when it ends. The rules are in `docs/app.md`.
@MainActor
final class ContinuedDownloads {
    private enum Stage {
        case idle
        /// The system may never answer.
        case asked(Date)
        case running(following: Task<Void, Never>, silence: Task<Void, Never>)
        /// What has to be written still is.
        case ending
    }

    /// How long the system may take to begin before somebody asks again.
    private static let startLimit: TimeInterval = 10
    /// How long nothing may come before the task ends.
    private static let silenceLimit: TimeInterval = 60

    /// Whether the app is on the screen.
    var isInFront = false

    private let task: any ContinuedTask
    private let now: () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private var stage = Stage.idle
    private weak var account: Account?
    private var report = DownloadReport()
    private var progress = ContinuedProgress()
    /// When a piece of a file came last.
    private var arrivedAt = Date.distantPast

    init(
        _ task: any ContinuedTask, now: @escaping () -> Date = { .now },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.task = task
        self.now = now
        self.sleep = sleep
        task.onStart = { [weak self] in self?.start() }
        task.onExpiration = { [weak self] in self?.expire() }
    }

    // MARK: The beginning

    /// The listener wants something on this device. Nothing else is a reason to ask, because the system only takes what
    /// somebody started. A task that runs already has more to do now.
    func request(for account: Account) {
        switch stage {
        case .idle: break
        case .asked(let date): guard abs(now().timeIntervalSince(date)) > Self.startLimit else { return }
        case .running, .ending: return
        }
        let downloads = account.session.downloads
        guard downloads.isUnderWay, downloads.pause == nil || downloads.pause == .noAnswer else { return }
        self.account = account
        (report, progress) = (DownloadReport(), ContinuedProgress())
        _ = progress.follow(downloads.tally)
        report.status = status(DownloadsNow(downloads))
        let date = now()
        stage = .asked(date)
        Task { [report] in
            if await !task.request(report), case .asked(date) = stage { stage = .idle }
        }
    }

    private func start() {
        switch stage {
        case .asked: break
        // The account went before the task came.
        case .idle: return task.end(isComplete: false)
        case .running, .ending: return
        }
        guard let account else {
            stage = .idle
            return task.end(isComplete: false)
        }
        arrivedAt = now()
        stage = .running(
            // The account gets another session when the listener signs in again.
            following: Task { [weak self] in
                for await downloads in Observations({ DownloadsNow(account.session.downloads) }) {
                    guard let self, !Task.isCancelled else { return }
                    follow(downloads)
                }
            },
            silence: Task { [weak self, now, sleep] in
                var rest = Self.silenceLimit
                while rest > 0 {
                    guard (try? await sleep(.seconds(rest.rounded(.up)))) != nil, let arrivedAt = self?.arrivedAt
                    else { return }
                    rest = Self.silenceLimit - now().timeIntervalSince(arrivedAt)
                }
                if !Task.isCancelled { self?.end(isComplete: false) }
            }
        )
    }

    // MARK: While it runs

    /// One look at the downloads.
    private struct DownloadsNow: Sendable {
        let tally: DownloadTally?
        let pause: DownloadPause?
        let isUnderWay: Bool
        let isMoving: Bool

        @MainActor
        init(_ downloads: Downloads) {
            tally = downloads.tally
            pause = downloads.pause
            isUnderWay = downloads.isUnderWay
            isMoving = !downloads.running.isEmpty
        }
    }

    private func follow(_ downloads: DownloadsNow) {
        guard downloads.isUnderWay else { return end(isComplete: true) }
        guard downloads.pause?.isAboutConnection != false else { return end(isComplete: false) }
        let old = report
        if progress.follow(downloads.tally) { arrivedAt = now() }
        report.completedUnitCount = progress.completedUnitCount
        report.status = status(downloads)
        if report != old { task.show(report) }
    }

    private func status(_ downloads: DownloadsNow) -> DownloadReport.Status {
        if downloads.pause != nil, !downloads.isMoving { return .waiting }
        // While only the lyrics of the last song come, that song stays.
        guard let tally = downloads.tally else { return report.status }
        return .song(min(tally.endedCount + 1, tally.songCount), of: tally.songCount)
    }

    // MARK: The end

    /// The account goes, or gets another session.
    func end() {
        account = nil
        end(isComplete: false)
    }

    private func end(isComplete: Bool) {
        switch stage {
        case .idle, .ending: return
        // What starts now has nothing to do.
        case .asked: return stage = .idle
        case .running(let following, let silence):
            following.cancel()
            silence.cancel()
        }
        stage = .idle
        if isComplete {
            report.completedUnitCount = DownloadReport.unitCount
            task.show(report)
        }
        task.end(isComplete: isComplete)
    }

    /// The downloads stop where they are until the listener comes back, because the system suspends the app.
    private func expire() {
        guard case .running(let following, let silence) = stage, !isInFront, let account else {
            // On the screen, they need no task.
            return end(isComplete: false)
        }
        following.cancel()
        silence.cancel()
        stage = .ending
        Task {
            await account.session.downloads.rest()
            stage = .idle
            task.end(isComplete: false)
        }
    }
}

/// How much of a task is done.
///
/// The system ends a task that does not get on, and a bar that goes back looks wrong. But songs are added while it
/// runs, and a file may start over. So what comes is always a part of what is left at that moment.
struct ContinuedProgress {
    /// Gets more with every piece that comes, and never less. The last unit is for the end.
    private(set) var completedUnitCount: Int64 = 0
    /// What is still to be done, 1...0.
    private var left = 1.0
    private var tally: DownloadTally?

    /// - Returns: Whether something came since the last time.
    mutating func follow(_ new: DownloadTally?) -> Bool {
        defer { tally = new }
        guard let new, let old = tally, new.done > old.done else { return false }
        let rest = max(Double(new.songCount) - new.done, 0)
        left *= rest / (rest + new.done - old.done)
        let count = Int64((1 - left) * Double(DownloadReport.unitCount))
        completedUnitCount = min(max(count, completedUnitCount + 1), DownloadReport.unitCount - 1)
        return true
    }
}

extension DownloadPause {
    /// Whether it may be over in a moment without the listener. A phone in a pocket loses its Wi-Fi now and then.
    fileprivate var isAboutConnection: Bool {
        switch self {
        case .noAnswer, .needsWiFi, .lowDataMode: true
        case .noSpace, .noStorage, .notAllowed, .signedOut: false
        }
    }
}
