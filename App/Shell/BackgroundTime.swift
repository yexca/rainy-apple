#if os(iOS)
import UIKit

/// Lets the app finish something after it left the screen.
enum BackgroundTime {
    static func run(_ name: String, _ work: @escaping () async -> Void) {
        var id = UIBackgroundTaskIdentifier.invalid
        func end() {
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
        // The system stops an app whose time is up and that did not say it is done.
        id = UIApplication.shared.beginBackgroundTask(withName: name) { MainActor.assumeIsolated { end() } }
        Task {
            await work()
            end()
        }
    }
}
#endif
