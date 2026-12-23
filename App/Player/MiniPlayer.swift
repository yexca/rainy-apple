#if os(iOS)
import RainyPlayer
import RainyScreens
import SwiftUI

/// The player above the tab bar. Tapping it opens Now Playing.
struct MiniPlayer: View {
    let transition: Namespace.ID
    let colorScheme: ColorScheme
    @Environment(Account.self) private var account
    @Environment(PlayerPresentation.self) private var presentation
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    private var player: PlayerStore { account.player }

    var body: some View {
        HStack(spacing: 4) {
            Button { presentation.isExpanded = true } label: {
                HStack(spacing: 10) {
                    CoverView(cover: player.current?.coverArt ?? "", width: 30, cornerRadius: 6)
                        .frame(width: 30)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(player.current?.title ?? String(localized: "Not Playing"))
                            .font(.subheadline.weight(.medium))
                        if let artist = player.current?.artist, !artist.isEmpty, placement != .inline {
                            Text(artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Now Playing")
            if player.current != nil {
                Group {
                    PlayPauseButton(player: player)
                    if placement != .inline {
                        Button("Next", systemImage: "forward.fill") { player.next() }
                    }
                }
                .buttonStyle(.icon)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Over covers, the system lets the text here turn white while the glass stays light (iOS 26.5).
        // With the app's own colors and some of its background, the text is readable on any cover.
        .background { Capsule().fill(.background.opacity(0.5)) }
        .environment(\.colorScheme, colorScheme)
        // The bar has one height, whatever the text size. Now Playing shows the same in full size.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .matchedTransitionSource(id: "player", in: transition)
    }
}
#endif
