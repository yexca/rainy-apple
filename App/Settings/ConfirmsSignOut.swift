import RainyScreens
import SwiftUI

extension View {
    /// Asks before the account and everything this device has of it are removed.
    func confirmsSignOut(of account: Account, isPresented: Binding<Bool>) -> some View {
        modifier(ConfirmsSignOut(account: account, isPresented: isPresented))
    }
}

private struct ConfirmsSignOut: ViewModifier {
    let account: Account
    @Binding var isPresented: Bool
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        // Read here: a change that only the message reads does not always update it.
        let loss = account.loss
        content.confirmationDialog("Sign out of this server?", isPresented: $isPresented, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await app.signOut() } }
        } message: {
            Text(verbatim: message(loss))
        }
    }

    private func message(_ loss: AccountLoss) -> String {
        let removed: LocalizedStringResource = if loss.hasDownloads {
            "The queue, covers, recent searches, and downloads on this device are removed."
        } else {
            "The queue, covers, and recent searches on this device are removed."
        }
        guard loss.unsentCount > 0 else { return String(localized: removed) }
        let unsent = String(localized: """
        \(loss.unsentCount) plays, favorites, or positions haven’t reached your server yet. What can’t be sent now is \
        lost.
        """)
        return [String(localized: removed), unsent].joined(separator: "\n\n")
    }
}
