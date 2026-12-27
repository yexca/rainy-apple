import RainyScreens
import SwiftUI

extension View {
    /// Asks what becomes of the account on this device when the listener signed in as somebody else.
    func asksToReplace(for app: AppModel) -> some View { modifier(AsksToReplace(app: app)) }
}

private struct AsksToReplace: ViewModifier {
    @Bindable var app: AppModel

    func body(content: Content) -> some View {
        content.alert(
            "Replace the account on this device?", isPresented: $app.isAskingToReplace, presenting: app.replacementLoss
        ) { _ in
            Button("Remove and Sign In", role: .destructive) { app.answerReplacement(true) }
            Button("Cancel", role: .cancel) { app.answerReplacement(false) }
        } message: { loss in
            Text(verbatim: message(loss))
        }
    }

    private func message(_ loss: AccountLoss) -> String {
        var parts = [String(localized: """
        Your server says that this is another account than before. It may have been set up anew. To go on, everything \
        of the old account is removed from this device.
        """)]
        if loss.hasDownloads { parts.append(String(localized: "Your downloads are removed, too.")) }
        if loss.hasOnlyCopies { parts.append(String(localized: DownloadLoss.some.text)) }
        if loss.unsentCount > 0 {
            parts.append(String(localized: """
            \(loss.unsentCount) plays, favorites, or positions that your server doesn’t have yet are lost.
            """))
        }
        return parts.joined(separator: "\n\n")
    }
}
