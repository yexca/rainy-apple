#if os(macOS)
import AppKit
import RainyScreens

/// Lets music and downloads go on without a window, and saves before the app ends.
final class AppDelegate: NSObject, NSApplicationDelegate {
    // Every window that opens sets it.
    weak var app: AppModel? {
        didSet { if let app, app !== oldValue { wakefulness.follow(app) } }
    }
    private let wakefulness = Wakefulness()

    func applicationDidFinishLaunching(_ notification: Notification) { MenuKeys.watch() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let app else { return .terminateNow }
        Task {
            await app.quit()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
#endif
