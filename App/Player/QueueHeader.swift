import RainyPlayer
import SwiftUI

struct QueueHeader: View {
    let player: PlayerStore
    let count: Int

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading) {
                Text("Playing Next")
                    .foregroundStyle(.sectionTitle)
                if count > 0 {
                    Text("\(count) songs")
                        .font(.caption)
                        .foregroundStyle(.quiet)
                }
            }
            Spacer()
            Button("Infinite Mode", systemImage: "infinity") { player.setInfinite(!player.isInfinite) }
                .buttonStyle(.icon(isOn: player.isInfinite))
                .help("Adds similar songs when the queue runs low")
            Button("Clear") { player.clearUpcoming() }
                .buttonStyle(.borderless)
                // The queue also lies on the colors of a cover, where the accent color may not be legible.
                .tint(.primary)
                .disabled(count == 0)
        }
        .textCase(nil)
    }
}
