import RainyPlayer
import SwiftUI

/// Shuffle, repeat, and infinite mode as menu items.
struct PlaybackModeItems: View {
    @Bindable var player: PlayerStore

    var body: some View {
        Button("Shuffle", systemImage: player.isShuffled ? "checkmark" : "shuffle") {
            player.setShuffled(!player.isShuffled)
        }
        Picker("Repeat", systemImage: "repeat", selection: $player.settings.repeatMode) {
            Text("Off").tag(RepeatMode.off)
            Text("All").tag(RepeatMode.all)
            Text("One").tag(RepeatMode.one)
        }
        Toggle("Infinite Mode", systemImage: "infinity", isOn: $player.settings.isInfinite)
    }
}
