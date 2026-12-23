import RainyPlayer
import RainyScreens
import SwiftUI

struct QueueRow: View {
    let entry: QueueEntry
    let isCurrent: Bool
    let action: () -> Void

    @Environment(Account.self) private var account
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var coverWidth = 40

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                CoverView(
                    cover: entry.coverArt, width: 40, cornerRadius: 6,
                    symbol: entry.isLive ? "dot.radiowaves.left.and.right" : "music.note"
                )
                .frame(width: min(coverWidth, 64))
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title)
                    if !entry.artist.isEmpty {
                        Text(entry.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
                .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
                Spacer(minLength: 0)
                if isCurrent {
                    PlayingSymbol(isPlaying: account.player.isPlaying)
                } else if entry.isSuggestion {
                    Image(systemName: "infinity")
                        .imageScale(.small)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Suggested by infinite mode")
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
