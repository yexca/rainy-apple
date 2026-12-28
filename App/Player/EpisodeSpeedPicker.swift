import RainyPlayer
import SwiftUI

/// How fast every episode plays, as the items of a menu.
struct EpisodeSpeedPicker: View {
    @Bindable var player: PlayerStore

    var body: some View {
        Picker("Episode Speed", selection: $player.settings.episodeSpeed) {
            ForEach(PlayerSettings.episodeSpeeds, id: \.self) { Text(verbatim: $0.speedText).tag($0) }
        }
    }
}

extension Double {
    /// As in 1.5×.
    var speedText: String { formatted(.number.precision(.fractionLength(0...2))) + "×" }
}
