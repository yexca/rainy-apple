import RainyScreens
import SwiftUI

/// Says above a list what it is narrowed down to, except the text, which its field shows. A tap takes a filter away.
struct ActiveFilters: View {
    let filter: ListFilterModel

    var body: some View {
        if filter.isStarred || filter.genre != nil || filter.years != nil {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if filter.isStarred {
                        chip(Text("Favorites"), "star.fill") { filter.isStarred = false }
                    }
                    if let genre = filter.genre {
                        chip(Text(genre), "guitars") { filter.genre = nil }
                    }
                    if let years = filter.years {
                        chip(Text(years.title), "calendar") { filter.years = nil }
                    }
                }
                .pageMargins(.horizontal)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            // Room for the glass of the buttons, which reaches a bit further than they do.
            .scrollClipDisabled()
        }
    }

    private func chip(_ title: Text, _ symbol: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                title.lineLimit(1)
                Image(systemName: "xmark")
                    .imageScale(.small)
                    .fontWeight(.semibold)
            }
            .font(.subheadline)
        }
        .buttonStyle(.glass)
        .accessibilityLabel(title)
        .accessibilityHint("Removes this filter")
    }
}
