import RainyScreens
import SwiftUI

/// The whole window: signing in, or the library.
struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        switch app.stage {
        case .starting:
            Color.clear
        case .locked:
            ContentUnavailableView {
                Label("Unlock This Device", systemImage: "lock")
            } description: {
                Text("Rainy can read your account after the device was unlocked once.")
            } actions: {
                Button("Try Again") { app.start() }
            }
        case .signedOut:
            SignInView(model: SignInModel(for: app))
        case .signedIn(let account):
            MainView(account: account)
                // Another account starts with nothing of this one.
                .id(ObjectIdentifier(account))
                .environment(account)
        }
    }
}
