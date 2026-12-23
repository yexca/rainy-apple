import RainyPlayer
import SwiftUI

/// How far the listener is in an episode; nothing for a new one.
struct EpisodeMark: View {
    let progress: EpisodeProgress

    var body: some View {
        Group {
            switch progress {
            case .new: EmptyView()
            case .played:
                Label("Played", systemImage: "checkmark.circle")
                    .labelStyle(.titleAndIcon)
                    // A list would line the text up with the symbols of other rows.
                    .labelIconToTitleSpacing(4)
            case .started(let fraction, let remaining):
                HStack(spacing: 8) {
                    bar(fraction)
                    if remaining > 0 { Text("\(remaining.lengthText) left") }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func bar(_ fraction: Double) -> some View {
        Capsule()
            .fill(.quaternary)
            .overlay(alignment: .leading) {
                // The smallest progress is still seen.
                GeometryReader { Capsule().fill(.tint).frame(width: max(4, $0.size.width * fraction)) }
            }
            .frame(width: 56, height: 4)
            .accessibilityElement()
            .accessibilityLabel("Started")
    }
}
