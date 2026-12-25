import SwiftUI

/// The covers of four albums as one, or a single one.
struct MixCover: View {
    let covers: [String]
    /// About how wide it is drawn, in points.
    let width: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        if covers.count == 4 {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow { cover(0); cover(1) }
                GridRow { cover(2); cover(3) }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(.rect(cornerRadius: cornerRadius))
            .accessibilityHidden(true)
        } else {
            CoverView(
                cover: covers.first ?? "", width: width, cornerRadius: cornerRadius, symbol: "sparkles",
                placeholder: .cover(for: "")
            )
        }
    }

    private func cover(_ index: Int) -> some View {
        CoverView(cover: covers[index], width: width / 2, cornerRadius: 0, placeholder: .cover(for: ""))
    }
}
