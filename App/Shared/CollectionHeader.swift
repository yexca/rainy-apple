import SwiftUI

/// The top of a page with songs: the cover next to the text, or above it where the window is narrow.
struct CollectionHeader<Cover: View, Details: View, Buttons: View>: View {
    let title: String
    /// Gets about how wide it is drawn, in points.
    @ViewBuilder let cover: (_ width: CGFloat) -> Cover
    @ViewBuilder let details: Details
    @ViewBuilder let buttons: Buttons

    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var textSize

    private var isNarrow: Bool { width == .compact || textSize.isAccessibilitySize }

    var body: some View {
        if isNarrow {
            VStack(spacing: 16) {
                cover(260)
                    .frame(maxWidth: 260)
                    .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
                text
                    .multilineTextAlignment(.center)
                buttons
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(alignment: .bottom, spacing: 24) {
                cover(220)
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

extension CollectionHeader where Cover == CoverView {
    init(
        cover: String, symbol: String, title: String,
        @ViewBuilder details: () -> Details, @ViewBuilder buttons: () -> Buttons
    ) {
        self.init(
            title: title, cover: { CoverView(cover: cover, width: $0, cornerRadius: 14, symbol: symbol) },
            details: details, buttons: buttons
        )
    }
}
