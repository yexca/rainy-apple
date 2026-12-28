import RainyPlayer
import SwiftUI

struct QueueButtons: View {
    let player: PlayerStore
    /// Nothing plays next.
    let isEmpty: Bool

    var body: some View {
        HStack(spacing: 4) {
            Button("Infinite Mode", systemImage: "infinity") { player.setInfinite(!player.isInfinite) }
                .buttonStyle(.icon(isOn: player.isInfinite))
                .help("Adds similar songs when the queue runs low")
            Button("Clear") { player.clearUpcoming() }
                .buttonStyle(.borderless)
                // The queue also lies on the colors of a cover, where the accent color may not be legible.
                .tint(.primary)
                .disabled(isEmpty)
        }
    }
}
