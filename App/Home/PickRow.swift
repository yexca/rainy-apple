import RainyModel
import RainyScreens
import SwiftUI

/// A picked song. Tapping it plays the songs next to it from here.
struct PickRow: View {
    let track: Track
    let reason: PickReason?
    let play: () -> Void
    @Environment(Account.self) private var account
    @Environment(\.dynamicTypeSize) private var textSize

    #if os(iOS)
    private static let height = 56.0
    private static let menuSize = 44.0
    #else
    private static let height = 52.0
    private static let menuSize = 32.0
    #endif

    private var isCurrent: Bool { account.player.current?.track?.id == track.id }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: play) {
                HStack(spacing: 12) {
                    SongLead(track: track, lead: .cover, isCurrent: isCurrent, isPlaying: account.player.isPlaying)
                    VStack(alignment: .leading, spacing: 2) {
                        SongTitle(track: track, isCurrent: isCurrent)
                        if let reason {
                            Text(reason.text)
                                .font(.caption)
                                .foregroundStyle(.quiet)
                                .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    SongDownloadMark(track: track.id)
                }
                .font(.subheadline)
                .padding(.vertical, 4)
                .frame(minHeight: Self.height)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!account.canPlay(track))
            .opacity(account.canPlay(track) ? 1 : 0.4)
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            Menu("More", systemImage: "ellipsis") { SongActions(track: track) }
                .menuStyle(.button)
                .buttonStyle(.icon(size: Self.menuSize, isQuiet: true))
                .menuIndicator(.hidden)
        }
        .contextMenu { SongActions(track: track) }
    }
}
