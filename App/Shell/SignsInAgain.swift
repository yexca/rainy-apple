import RainyAPI
import RainyScreens
import SwiftUI

extension View {
    /// Asks for the password when the server ended the session. For the window and for the sheets that it shows itself.
    /// A sheet of a page closes when the window asks, and with it would go what it asks by itself.
    func signsInAgain() -> some View { modifier(SignsInAgain()) }
}

private struct SignsInAgain: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(Account.self) private var account
    @Environment(PlayerPresentation.self) private var presentation
    @State private var isAsking = false

    func body(content: Content) -> some View {
        content
            .onChange(of: account.session.isSignedOut, initial: true) { _, isSignedOut in
                // The player covers the window, and only one thing can.
                if isSignedOut { presentation.isExpanded = false }
                isAsking = isSignedOut
            }
            .sheet(isPresented: $isAsking) {
                SignInView(model: SignInModel(for: app, again: account.credential))
                    .interactiveDismissDisabled()
                    .asksToReplace(for: app)
                    .showsNotices()
                    #if os(macOS)
                    .frame(width: 440, height: 480)
                    #endif
            }
    }
}
