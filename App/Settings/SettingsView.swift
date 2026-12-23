import RainyScreens
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let account = app.account {
            Form {
                AccountSettings(account: account)
                PlaybackSettings(player: account.player)
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("Not Signed In", systemImage: "person.crop.circle")
        }
    }
}
