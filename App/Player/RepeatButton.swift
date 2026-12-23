import RainyPlayer
import SwiftUI

/// Goes through off, all, and one.
struct RepeatButton: View {
    let player: PlayerStore

    var body: some View {
        Button("Repeat", systemImage: player.repeatMode == .one ? "repeat.1" : "repeat") {
            player.setRepeatMode(next)
        }
        .buttonStyle(.icon(isOn: player.repeatMode != .off))
        .accessibilityValue(value)
    }

    private var next: RepeatMode {
        switch player.repeatMode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }

    private var value: Text {
        switch player.repeatMode {
        case .off: Text("Off")
        case .all: Text("All")
        case .one: Text("One")
        }
    }
}
