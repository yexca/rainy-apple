import RainyScreens
import SwiftUI

struct LookSettingsSection: View {
    @Bindable var app: AppModel

    var body: some View {
        Section {
            Toggle("Immersive Mode", isOn: $app.look.isImmersive)
        } header: {
            Text("Appearance")
                .foregroundStyle(.sectionTitle)
        } footer: {
            Text("""
            The cover of the page you are on, or of the song that plays, colors the whole app. Now Playing always has \
            the colors of its cover.
            """)
            .foregroundStyle(.sectionTitle)
        }
    }
}
