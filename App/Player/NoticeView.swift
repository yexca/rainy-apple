import RainyScreens
import SwiftUI

extension View {
    /// Shows short notices at the bottom. What covers the page needs its own, or nobody sees them.
    func showsNotices() -> some View {
        overlay(alignment: .bottom) { NoticeView().padding() }
    }
}

/// The latest thing the app has to say.
struct NoticeView: View {
    @Environment(Account.self) private var account
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        let message = NoticeMessage(account)
        ZStack {
            if let message {
                NoticeCard(message: message)
                    .id(message.id)
                    .transition(reducesMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth, value: message?.id)
    }
}
