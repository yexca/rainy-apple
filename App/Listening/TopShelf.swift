import RainyModel
import RainyScreens
import SwiftUI

/// The most played artists or albums side by side.
struct TopShelf: View {
    enum Kind { case artists, albums }

    let title: LocalizedStringResource
    let entries: [ListeningReport.TopEntry]
    let kind: Kind
    @Environment(\.horizontalSizeClass) private var width
    @ScaledMetric(relativeTo: .subheadline) private var cardWidth = 130

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title).pageMargins(.horizontal)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(entries.indices, id: \.self) { index in
                        TopCard(entry: entries[index], rank: index + 1, kind: kind)
                            .frame(width: min(cardWidth, 240))
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, width.pageMargin, for: .scrollContent)
        }
    }
}

private struct TopCard: View {
    let entry: ListeningReport.TopEntry
    let rank: Int
    let kind: TopShelf.Kind
    @Environment(\.dynamicTypeSize) private var textSize

    private var page: Destination {
        switch kind {
        case .artists: .artist(Artist.ID(entry.id))
        case .albums: .album(Album.ID(entry.id))
        }
    }

    private var collection: SongCollection {
        switch kind {
        case .artists: .artist(Artist.ID(entry.id))
        case .albums: .album(Album.ID(entry.id))
        }
    }

    var body: some View {
        if entry.available {
            NavigationLink(value: page) { content }
                .buttonStyle(.plain)
                .contextMenu { CollectionActions(collection: collection) }
        } else {
            content
                .opacity(0.6)
                .accessibilityElement(children: .combine)
                .accessibilityHint("No Longer in the Library")
                .help("No Longer in the Library")
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverView(
                cover: entry.coverArt, width: 160, cornerRadius: kind == .artists ? 200 : 10,
                symbol: kind == .artists ? "music.microphone" : "square.stack",
                placeholder: kind == .artists ? .artist : .cover(for: entry.name)
            )
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Text(rank, format: .number).foregroundStyle(.quiet)) \(entry.name)")
                if kind == .albums, !entry.artist.isEmpty {
                    Text(entry.artist)
                        .foregroundStyle(.quiet)
                }
                Text("\(entry.plays) plays")
                    .foregroundStyle(.quiet)
            }
            .font(.subheadline)
            .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
            .multilineTextAlignment(.leading)
        }
        .contentShape(.rect)
    }
}
