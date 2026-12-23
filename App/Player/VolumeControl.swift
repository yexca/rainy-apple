#if os(macOS)
import RainyPlayer
import SwiftUI

/// The app's own volume. On iPhone and iPad the system's buttons do this.
struct VolumeControl: View {
    @Bindable var player: PlayerStore

    private var symbol: String { player.isMuted ? "speaker.slash" : "speaker.wave.2" }

    var body: some View {
        HStack(spacing: 2) {
            Button(player.isMuted ? "Unmute" : "Mute", systemImage: symbol) { player.setMuted(!player.isMuted) }
            Slider(value: $player.settings.volume, in: 0...1) { Text("Volume") }
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 76)
        }
        .onChange(of: player.settings.volume) { player.setMuted(false) }
    }
}
#endif
