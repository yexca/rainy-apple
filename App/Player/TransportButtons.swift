import RainyPlayer
import SwiftUI

/// Shuffle, back, play, forward, repeat.
struct TransportButtons: View {
    let player: PlayerStore

    var body: some View {
        HStack {
            Button("Shuffle", systemImage: "shuffle") { player.setShuffled(!player.isShuffled) }
                .buttonStyle(.icon(isOn: player.isShuffled))
            Spacer()
            Button("Previous", systemImage: "backward.fill") { player.previous() }
                .font(.title)
            Spacer()
            PlayPauseButton(player: player)
                .font(.system(.largeTitle).scaled(by: 1.3))
                .buttonStyle(.icon(size: 64))
            Spacer()
            Button("Next", systemImage: "forward.fill") { player.next() }
                .font(.title)
            Spacer()
            RepeatButton(player: player)
        }
        .buttonStyle(.icon(size: 52))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}
