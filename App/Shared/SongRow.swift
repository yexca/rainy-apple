import RainyModel
import RainyPlayer
import RainyScreens
import SwiftUI

/// A song in a list. Tapping it plays the list from here.
struct SongRow: View {
    enum Lead: Equatable {
        case cover
        /// Its place on the album.
        case number(Int)
        /// The day an episode came out, where its show is in that order.
        case date(PartialDate?)
    }

    let track: Track
    var lead = Lead.cover
    var page: Destination?
    /// Said above the list already, so rows with nothing to add leave it out.
    var artist = ""
    /// How far the listener is in an episode, where that is known.
    var progress: EpisodeProgress?
    /// Takes the song out of the playlist on the page.
    var remove: (() -> Void)?
    let play: () -> Void

    @Environment(Account.self) private var account
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var textSize

    #if os(iOS)
    private static let height = 48.0
    private static let menuSize = 44.0
    #else
    private static let height = 36.0
    private static let menuSize = 36.0
    #endif

    private var isCurrent: Bool { account.player.current?.track?.id == track.id }
    private var showsAlbum: Bool {
        guard case .cover = lead, let album = track.albumId else { return false }
        return width != .compact && !textSize.isAccessibilitySize && page != .album(album)
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: play) {
                HStack(spacing: 12) {
                    SongLead(track: track, lead: lead, isCurrent: isCurrent, isPlaying: account.player.isPlaying)
                    VStack(alignment: .leading, spacing: 4) {
                        SongTitle(track: track, isCurrent: isCurrent, showsArtist: track.artist != artist)
                        if let progress { EpisodeMark(progress: progress) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if showsAlbum {
                        Text(track.album)
                            .foregroundStyle(.quiet)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if account.stars.isStarred(track) {
                        Image(systemName: "star.fill")
                            .imageScale(.small)
                            .foregroundStyle(.tint)
                            .accessibilityLabel("In Favorites")
                    }
                    if track.duration > 0, !textSize.isAccessibilitySize {
                        Text(track.duration.clockText)
                            .monospacedDigit()
                            .foregroundStyle(.quiet)
                            .accessibilityLabel(track.duration.spokenText)
                    }
                }
                .font(.subheadline)
                .frame(minHeight: Self.height)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(track.missing)
            .opacity(track.missing ? 0.4 : 1)
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            if track.segmentCount > 0, !track.missing, !textSize.isAccessibilitySize { SegmentsButton(track: track) }
            Menu("More", systemImage: "ellipsis") {
                SongActions(track: track, page: page, remove: remove)
            }
            .menuStyle(.button)
            .buttonStyle(.icon(size: Self.menuSize, isQuiet: true))
            .menuIndicator(.hidden)
        }
        // The height is inside the button, because the space a list adds around it does not react.
        .listRowInsets(.vertical, 6)
        .contextMenu { SongActions(track: track, page: page, remove: remove) }
        .swipeActions(edge: .leading) {
            if !track.missing {
                Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                    account.playNext([track])
                }
                .filledByCover(otherwise: .accentColor)
            }
        }
        .swipeActions(edge: .trailing) {
            if !track.missing {
                Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") {
                    account.addToQueue([track])
                }
                .tint(.indigo)
            }
        }
    }
}
