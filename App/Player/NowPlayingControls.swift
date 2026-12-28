import RainyPlayer
import RainyScreens
import SwiftUI

/// Everything below the cover.
struct NowPlayingControls: View {
    let entry: QueueEntry
    @Environment(Account.self) private var account
    @Environment(PlayerPresentation.self) private var presentation
    @Environment(\.dynamicTypeSize) private var textSize

    private var player: PlayerStore { account.player }

    var body: some View {
        VStack(spacing: 14) {
            // With large text, the lyrics or the queue need this space.
            if presentation.panel == nil || !textSize.isAccessibilitySize {
                HStack(spacing: 12) {
                    EntryTitle(entry: entry)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let track = entry.track {
                        StarButton(item: track)
                            .buttonStyle(.icon)
                            .font(.title2)
                    }
                }
            }
            PlaybackProgress(player: player)
            if player.phase == .reconnecting {
                Label("Playback continues when the connection is back.", systemImage: "wifi.exclamationmark")
                    .font(.footnote)
                    .foregroundStyle(.quiet)
            }
            TransportButtons(player: player)
            HStack {
                panelButton(.lyrics)
                Spacer()
                if entry.isEpisode {
                    EpisodeSpeedMenu(player: player)
                        .menuStyle(.button)
                        .menuIndicator(.hidden)
                        .buttonStyle(.plain)
                    Spacer()
                }
                SleepTimerMenu(player: player)
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(.icon(isOn: player.stopTimer.sleep != nil))
                Spacer()
                RouteButton()
                    #if os(macOS)
                    // Here the symbol fills the view.
                    .frame(width: 20, height: 20)
                    #endif
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("AirPlay")
                Spacer()
                panelButton(.queue)
            }
            .font(.title3)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }

    private func panelButton(_ panel: PlayerPanel) -> some View {
        Button(String(localized: panel.title), systemImage: panel.symbol) { presentation.toggle(panel) }
            .buttonStyle(.icon(isOn: presentation.panel == panel))
    }
}
