import SwiftUI

/// Boxes of one size: as many next to each other as there is room for, and never one alone in the last row where the
/// others are not.
struct TileGrid: Layout {
    /// From the most to the fewest.
    var columns = [4, 2, 1]
    var minimum = 145.0
    var spacing = 12.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width = proposal.width ?? minimum
        let rows = heights(in: width, subviews)
        return CGSize(width: width, height: rows.reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let count = count(in: bounds.width)
        let width = tileWidth(in: bounds.width)
        var top = bounds.minY
        for (row, height) in heights(in: bounds.width, subviews).enumerated() {
            for (column, tile) in subviews.dropFirst(row * count).prefix(count).enumerated() {
                tile.place(
                    at: CGPoint(x: bounds.minX + CGFloat(column) * (width + spacing), y: top),
                    proposal: ProposedViewSize(width: width, height: height)
                )
            }
            top += height + spacing
        }
    }

    private func count(in width: CGFloat) -> Int {
        columns.first { CGFloat($0) * (minimum + spacing) - spacing <= width } ?? 1
    }

    private func tileWidth(in width: CGFloat) -> CGFloat {
        let count = CGFloat(count(in: width))
        return max(0, (width - spacing * (count - 1)) / count)
    }

    /// A row is as high as its highest box.
    private func heights(in width: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        let proposal = ProposedViewSize(width: tileWidth(in: width), height: nil)
        let heights = subviews.map { $0.sizeThatFits(proposal).height }
        return stride(from: 0, to: heights.count, by: count(in: width)).map { start in
            heights[start...].prefix(count(in: width)).max() ?? 0
        }
    }
}
