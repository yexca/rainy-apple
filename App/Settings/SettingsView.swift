import RainyScreens
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let account = app.account {
            Form {
                Group {
                    AccountSettings(account: account)
                    LookSettingsSection(app: app)
                    MascotSection(app: app)
                    PlaybackSettings(player: account.player)
                    DownloadSettingsSection(app: app, account: account)
                    AboutSection()
                }
                .coverColoredRows()
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("Not Signed In", systemImage: "person.crop.circle")
        }
    }
}
