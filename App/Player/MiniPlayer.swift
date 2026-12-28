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
    @Environment(\.coverPalette) private var palette

    private var player: PlayerStore { account.player }
    private var background: AnyShapeStyle {
        palette.map { AnyShapeStyle(Color($0.base)) } ?? AnyShapeStyle(.background)
    }

    var body: some View {
        HStack(spacing: 4) {
            Button { presentation.isExpanded = true } label: {
                HStack(spacing: 10) {
                    EntryCover(entry: player.current, width: 30)
                        .frame(width: 30)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(player.current?.title ?? String(localized: "Not Playing"))
                            .font(.subheadline.weight(.medium))
                        if let artist = player.current?.artist, !artist.isEmpty, placement != .inline {
                            Text(artist)
                                .font(.caption)
                                .foregroundStyle(.quiet)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Now Playing")
            if let entry = player.current {
                Group {
                    PlayPauseButton(player: player)
                    if placement == .inline {
                        EmptyView()
                    } else if entry.isEpisode {
                        SkipButton(player: player, direction: .forward)
                    } else {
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
        .background { Capsule().fill(background.opacity(0.5)) }
        .environment(\.colorScheme, colorScheme)
        // The bar has one height, whatever the text size. Now Playing shows the same in full size.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .matchedTransitionSource(id: "player", in: transition)
    }
}
#endif
