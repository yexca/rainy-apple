#if os(macOS)
import RainyScreens
import SwiftUI

struct SettingsWindow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let account = app.account {
            ColoredSettings()
                // Another account starts with nothing of this one.
                .id(ObjectIdentifier(account))
                .environment(account)
        } else {
            SettingsView()
        }
    }
}

/// There is no page of the library here, so the colors are those of the song that plays.
private struct ColoredSettings: View {
    @State private var covers = CoverStore()
    @State private var colors = WindowColors()

    var body: some View {
        SettingsView()
            .coverColoredWindow()
            .showsColors(of: colors)
            .followsCovers(colors, page: nil)
            .environment(covers)
    }
}
#endif
