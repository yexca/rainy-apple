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
    /// What is wrong with the song.
    var note: LocalizedStringResource?
    /// The server does not have the song, so it only plays from this device.
    var needsFile = false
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
    private var canPlay: Bool { needsFile ? account.isHere(track) : account.canPlay(track) }
    private var isLost: Bool { needsFile ? !account.isHere(track) : account.isLost(track) }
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
                        if let note {
                            Text(note)
                                .font(.caption)
                                .foregroundStyle(.quiet)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if showsAlbum {
                        Text(track.album)
                            .foregroundStyle(.quiet)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    SongDownloadMark(track: track.id)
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
            .disabled(!canPlay)
            .opacity(canPlay ? 1 : 0.4)
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            if track.segmentCount > 0, !isLost, !textSize.isAccessibilitySize { SegmentsButton(track: track) }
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
            if !isLost {
                Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                    account.playNext([track])
                }
                .filledByCover(otherwise: .accentColor)
            }
        }
        .swipeActions(edge: .trailing) {
            if !isLost {
                Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") {
                    account.addToQueue([track])
                }
                .tint(.indigo)
            }
        }
    }
}
