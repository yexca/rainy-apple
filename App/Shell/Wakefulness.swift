#if os(macOS)
import Foundation
import Observation
import RainyScreens

/// The system slows an app down that has no window in sight and makes no sound, and its downloads with it. This keeps
/// the app awake while something comes. The Mac still goes to sleep when its owner wants that.
final class Wakefulness {
    private var activity: (any NSObjectProtocol)?
    private var following: Task<Void, Never>?

    func follow(_ app: AppModel) {
        following?.cancel()
        following = Task { [weak self, weak app] in
            for await isDownloading in Observations({ app?.account?.isDownloading == true }) {
                guard !Task.isCancelled else { return }
                self?.stayAwake(isDownloading)
            }
        }
    }

    private func stayAwake(_ isNeeded: Bool) {
        if isNeeded, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "downloads"
            )
        } else if !isNeeded, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }
}
#endif
