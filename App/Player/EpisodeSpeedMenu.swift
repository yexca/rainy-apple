import RainyPlayer
import SwiftUI

/// How fast episodes play, and the modes whose buttons give way to those that skip.
struct EpisodeSpeedMenu: View {
    let player: PlayerStore

    private var speed: Double { player.settings.episodeSpeed }

    var body: some View {
        Menu {
            EpisodeSpeedPicker(player: player)
                .pickerStyle(.inline)
            Divider()
            PlaybackModeItems(player: player)
                // By itself, the menu would show the choices for repeat without saying what they are.
                .pickerStyle(.menu)
        } label: {
            Text(verbatim: speed.speedText)
                .foregroundStyle(speed == 1 ? AnyShapeStyle(.quiet) : AnyShapeStyle(.primary))
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .fixedSize()
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Episode Speed")
        .accessibilityValue(Text(verbatim: speed.speedText))
    }
}
