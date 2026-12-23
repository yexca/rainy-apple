import SwiftUI

/// Marks the song that plays, or that is paused.
struct PlayingSymbol: View {
    let isPlaying: Bool
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        Image(systemName: "waveform")
            .symbolEffect(.variableColor.iterative, isActive: isPlaying && !reducesMotion)
            .accessibilityLabel(isPlaying ? "Now Playing" : "Paused")
    }
}
