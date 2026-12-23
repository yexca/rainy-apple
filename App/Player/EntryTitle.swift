import RainyPlayer
import RainyScreens
import SwiftUI

/// What plays, in words.
struct EntryTitle: View {
    let entry: QueueEntry
    @Environment(\.openPage) private var openPage
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.title)
                .font(.title2.bold())
            if !entry.artist.isEmpty {
                if let artist = entry.track?.artists.first?.id ?? entry.track?.artistId {
                    Button(entry.artist) { openPage(.artist(artist)) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Goes to the artist")
                } else {
                    Text(entry.artist)
                }
            }
        }
        .foregroundStyle(.primary, .secondary)
        .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
        .multilineTextAlignment(.leading)
    }
}
