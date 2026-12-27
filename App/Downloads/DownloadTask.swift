#if os(iOS)
import BackgroundTasks
import OSLog
import RainyScreens

/// The system's task for downloads that the listener asked for. They go on with it when the app leaves the screen, and
/// the lock screen shows how far they are. When there is one, and for how long, is decided by the package.
///
/// There is only one of these, because the system ends an app that registers a name twice.
final class DownloadTask: ContinuedTask {
    static let shared = DownloadTask()

    var onStart: () -> Void = {}
    var onExpiration: () -> Void = {}

    /// `Info.plist` has the same one.
    private nonisolated static let identifier = "\(Bundle.main.bundleIdentifier ?? "").downloads"
    private static let title: LocalizedStringResource = "Downloading Music"

    private var task: BGContinuedProcessingTask?
    /// The system takes a name also after the start of the app, unlike those of its other tasks.
    private lazy var isRegistered = BGTaskScheduler.shared.register(
        forTaskWithIdentifier: Self.identifier, using: .main
    ) { [weak self] in self?.start($0) }
    /// Numbers only: what happens to a task cannot be seen in any other way.
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "downloads")

    private init() {}

    func request(_ report: DownloadReport) async -> Bool {
        guard isRegistered else {
            log.error("unregistered")
            return false
        }
        do {
            try await Self.submit(title: String(localized: Self.title), subtitle: String(localized: report.text))
            log.notice("requested")
            return true
        } catch {
            // `BGTaskScheduler.Error.Code` has the numbers.
            log.error("refused:\((error as NSError).code)")
            return false
        }
    }

    /// The system warns of doing this on the main thread.
    @concurrent
    private static func submit(title: String, subtitle: String) async throws {
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: title, subtitle: subtitle)
        // Otherwise the system could start the app for it later.
        request.strategy = .fail
        if #available(iOS 27, *) {
            try await BGTaskScheduler.shared.submitTaskRequest(request)
        } else {
            try BGTaskScheduler.shared.submit(request)
        }
    }

    private func start(_ new: BGTask) {
        guard task == nil, let new = new as? BGContinuedProcessingTask else {
            return new.setTaskCompleted(success: false)
        }
        log.notice("started")
        task = new
        new.progress.totalUnitCount = DownloadReport.unitCount
        // Nothing says on which thread this comes.
        new.expirationHandler = { @Sendable [weak self] in Task { @MainActor in self?.expire() } }
        onStart()
    }

    private func expire() {
        guard let task else { return }
        log.notice("expired:\(task.progress.completedUnitCount)")
        onExpiration()
    }

    func show(_ report: DownloadReport) {
        guard let task else { return }
        task.progress.completedUnitCount = report.completedUnitCount
        let subtitle = String(localized: report.text)
        if task.subtitle != subtitle { task.updateTitle(task.title, subtitle: subtitle) }
    }

    func end(isComplete: Bool) {
        guard let task else { return }
        log.notice("ended:\(isComplete)")
        self.task = nil
        task.setTaskCompleted(success: isComplete)
    }
}

extension DownloadReport {
    var text: LocalizedStringResource {
        switch status {
        case .waiting: "Waiting for a connection"
        case .song(let number, let count): "Song \(number) of \(count)"
        }
    }
}
#endif
