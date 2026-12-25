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

    private var canPlay: Bool { account.canPlay(entry) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                EntryCover(entry: entry, width: 40, isInList: true)
                    .frame(width: min(coverWidth, 64))
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title)
                    if !entry.artist.isEmpty {
                        Text(entry.artist)
                            .font(.caption)
                            .foregroundStyle(.quiet)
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
                        .foregroundStyle(.quiet)
                        .accessibilityLabel("Suggested by infinite mode")
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(canPlay ? 1 : 0.4)
        // It can still be chosen, and then waits for the connection or gives way to another one.
        .accessibilityHint(canPlay ? Text(verbatim: "") : Text("Needs a connection"))
    }
}
