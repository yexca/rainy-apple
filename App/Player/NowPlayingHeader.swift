import RainyScreens
import SwiftUI

struct NowPlayingHeader: View {
    @Environment(Account.self) private var account
    @Environment(PlayerPresentation.self) private var presentation

    var body: some View {
        HStack {
            Button("Close", systemImage: "chevron.down") { presentation.isExpanded = false }
                .keyboardShortcut(.cancelAction)
            Spacer()
            if let track = account.player.current?.track {
                Menu("More", systemImage: "ellipsis") { SongActions(track: track) }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
            }
        }
        .buttonStyle(.icon)
        .font(.title3.weight(.semibold))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal)
        #if os(iOS)
        // On an iPad, a window has its own buttons in this corner. A Mac hides them with the toolbar.
        .containerCornerOffset(.leading, sizeToFit: true)
        #else
        .padding(.top, 4)
        #endif
    }
}
