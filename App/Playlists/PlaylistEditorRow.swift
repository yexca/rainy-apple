import RainyScreens
import SwiftUI

struct PlaylistEditorRow: View {
    let row: PlaylistRow
    let model: PlaylistModel

    #if os(iOS)
    private static let buttonSize = 44.0
    #else
    private static let buttonSize = 28.0
    #endif

    var body: some View {
        HStack(spacing: 12) {
            Button("Remove \(row.track.title)", systemImage: "minus.circle.fill", role: .destructive, action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .red)
                .frame(width: Self.buttonSize, height: Self.buttonSize)
            HStack(spacing: 12) {
                SongLead(track: row.track, lead: .cover, isCurrent: false, isPlaying: false)
                SongTitle(track: row.track, isCurrent: false)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            // The system names the handle of a row after what is read first.
            .accessibilitySortPriority(1)
            // Who cannot drag moves a row with these.
            .accessibilityActions { moves }
            #if os(macOS)
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            #endif
        }
        .listRowInsets(.vertical, 6)
        #if os(macOS)
        .contextMenu {
            moves
            Divider()
            Button("Remove", systemImage: "trash", role: .destructive, action: remove)
        }
        #endif
    }

    @ViewBuilder private var moves: some View {
        if model.edit?.canMove(row.id, .up) == true {
            Button("Move Up", systemImage: "arrow.up") { model.edit?.move(row.id, .up) }
        }
        if model.edit?.canMove(row.id, .down) == true {
            Button("Move Down", systemImage: "arrow.down") { model.edit?.move(row.id, .down) }
        }
    }

    private func remove() { withAnimation { model.edit?.remove(row.id) } }
}
