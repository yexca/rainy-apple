import RainyModel
import RainyScreens
import SwiftUI

/// A song that was played. It can be gone since then; its names are still known.
struct PlayedSongRow<Detail: View>: View {
    /// nil for a song that is gone.
    let track: Track?
    let title: String
    /// Under the title.
    let artist: String
    var cover = ""
    let placeholder: PlaceholderArt
    var rank: Int?
    @ViewBuilder let detail: Detail
    let play: () -> Void

    @Environment(Account.self) private var account
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var coverWidth = 44
    @ScaledMetric(relativeTo: .subheadline) private var rankWidth = 22

    #if os(iOS)
    private static var menuSize: Double { 44 }
    #else
    private static var menuSize: Double { 32 }
    #endif

    private var canPlay: Bool { track.map(account.canPlay) ?? false }
    private var isCurrent: Bool { track != nil && account.player.current?.track?.id == track?.id }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: play) {
                HStack(spacing: 12) {
                    if let rank {
                        Text(rank, format: .number)
                            .monospacedDigit()
                            .foregroundStyle(.quiet)
                            .frame(minWidth: min(rankWidth, 44))
                    }
                    picture
                        .frame(width: min(coverWidth, 72))
                    let layout = textSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        names
                            .frame(maxWidth: .infinity, alignment: .leading)
                        detail
                            .monospacedDigit()
                            .foregroundStyle(.quiet)
                    }
                }
                .font(.subheadline)
                .padding(.vertical, 4)
                .frame(minHeight: 48)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!canPlay)
            // One that is gone says so in words.
            .opacity(canPlay || track == nil ? 1 : 0.4)
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            if let track {
                Menu("More", systemImage: "ellipsis") { SongActions(track: track) }
                    .menuStyle(.button)
                    .buttonStyle(.icon(size: Self.menuSize, isQuiet: true))
                    .menuIndicator(.hidden)
            } else {
                Color.clear.frame(width: Self.menuSize, height: 1)
            }
        }
        .contextMenu { if let track { SongActions(track: track) } }
    }

    @ViewBuilder
    private var picture: some View {
        if let track {
            SongLead(track: track, lead: .cover, isCurrent: isCurrent, isPlaying: account.player.isPlaying)
        } else {
            CoverView(cover: cover, width: 44, cornerRadius: 6, placeholder: placeholder)
                .opacity(0.5)
        }
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: 2) {
            (title.isEmpty ? Text("Unknown Song") : Text(verbatim: title))
                .font(.body)
                .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            if !artist.isEmpty {
                Text(verbatim: artist)
                    .foregroundStyle(.quiet)
            }
            if track == nil {
                Text("No Longer in the Library")
                    .font(.caption)
                    .foregroundStyle(.quiet)
                    .lineLimit(textSize.isAccessibilitySize ? nil : 1)
            }
        }
        .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
        .multilineTextAlignment(.leading)
    }
}
