import RainyPlayer
import SwiftUI

/// Shows what tapping does, and that a song is on its way.
struct PlayPauseButton: View {
    let player: PlayerStore

    private var isWaiting: Bool { player.phase == .loading || player.phase == .reconnecting }

    var body: some View {
        Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") {
            player.togglePlayPause()
        }
        .contentTransition(.symbolEffect(.replace))
        .opacity(isWaiting ? 0.45 : 1)
        .accessibilityValue(isWaiting ? Text("Loading") : Text(verbatim: ""))
    }
}
