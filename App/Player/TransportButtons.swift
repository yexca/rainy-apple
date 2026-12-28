import RainyPlayer
import SwiftUI

/// Shuffle, previous, play, next, repeat. In an episode, the way back and forward takes the place of the modes.
struct TransportButtons: View {
    let player: PlayerStore

    private var isEpisode: Bool { player.current?.isEpisode == true }

    var body: some View {
        HStack {
            if isEpisode {
                previous.font(.title3)
                Spacer()
                SkipButton(player: player, direction: .back).font(.title)
            } else {
                Button("Shuffle", systemImage: "shuffle") { player.setShuffled(!player.isShuffled) }
                    .buttonStyle(.icon(isOn: player.isShuffled))
                Spacer()
                previous.font(.title)
            }
            Spacer()
            PlayPauseButton(player: player)
                .font(.system(.largeTitle).scaled(by: 1.3))
                .buttonStyle(.icon(size: 64))
            Spacer()
            if isEpisode {
                SkipButton(player: player, direction: .forward).font(.title)
                Spacer()
                next.font(.title3)
            } else {
                next.font(.title)
                Spacer()
                RepeatButton(player: player)
            }
        }
        .buttonStyle(.icon(size: 52))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var previous: some View {
        Button("Previous", systemImage: "backward.fill") { player.previous() }
    }

    private var next: some View {
        Button("Next", systemImage: "forward.fill") { player.next() }
    }
}
