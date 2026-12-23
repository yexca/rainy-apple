import SwiftUI

/// The top of a page with songs: the cover next to the text, or above it where the window is narrow.
struct CollectionHeader<Details: View, Buttons: View>: View {
    let cover: String
    let symbol: String
    let title: String
    @ViewBuilder let details: Details
    @ViewBuilder let buttons: Buttons

    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var textSize

    private var isNarrow: Bool { width == .compact || textSize.isAccessibilitySize }

    var body: some View {
        if isNarrow {
            VStack(spacing: 16) {
                CoverView(cover: cover, width: 260, cornerRadius: 14, symbol: symbol)
                    .frame(maxWidth: 260)
                    .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
                text
                    .multilineTextAlignment(.center)
                buttons
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(alignment: .bottom, spacing: 24) {
                CoverView(cover: cover, width: 220, cornerRadius: 14, symbol: symbol)
                    .frame(width: 220)
                    .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
                VStack(alignment: .leading, spacing: 16) {
                    text
                    buttons
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var text: some View {
        VStack(alignment: isNarrow ? .center : .leading, spacing: 4) {
            Text(title)
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            details
        }
        // A row of a list would rather cut the text than grow.
        .fixedSize(horizontal: false, vertical: true)
    }
}
