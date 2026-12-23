import RainyScreens
import SwiftUI

extension View {
    /// Reads each notice out and takes it away after a while. Once in a window, wherever the notice is shown.
    func dismissesNotices() -> some View { modifier(DismissesNotices()) }
}

private struct DismissesNotices: ViewModifier {
    @Environment(Account.self) private var account
    @Environment(\.scenePhase) private var phase

    private struct Showing: Equatable {
        let notice: AnyHashable?
        /// Whatever happens while nobody looks is still there when they come back.
        let isSeen: Bool
    }

    func body(content: Content) -> some View {
        let message = NoticeMessage(account)
        content.task(id: Showing(notice: message?.id, isSeen: phase == .active)) {
            guard let message, phase == .active else { return }
            AccessibilityNotification.Announcement(String(localized: message.title)).post()
            // Long enough to read it and to reach the button.
            let time = message.action == nil ? 4 : 10
            guard (try? await Task.sleep(for: .seconds(time))) != nil else { return }
            message.dismiss()
        }
    }
}
