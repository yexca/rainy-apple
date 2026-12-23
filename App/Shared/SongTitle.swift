import RainyModel
import SwiftUI

struct SongTitle: View {
    let track: Track
    let isCurrent: Bool
    var showsArtist = true
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(track.title)
                .font(.body)
                .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            if showsArtist, !track.artist.isEmpty {
                Text(track.artist)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
        .multilineTextAlignment(.leading)
    }
}
