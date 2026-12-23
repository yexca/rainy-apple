import SwiftUI

extension View {
    /// Keeps content as far from the edges as the system keeps titles and list rows.
    func pageMargins(_ edges: Edge.Set = .all) -> some View { modifier(PageMargins(edges: edges)) }
}

extension View {
    /// The look of a list that is a page of its own.
    func pageList() -> some View {
        listStyle(.plain)
            #if os(macOS)
            // Without this, rows reach the sidebar and the edge of the window.
            .safeAreaPadding(.horizontal, 12)
            #endif
    }
}

extension UserInterfaceSizeClass? {
    var pageMargin: CGFloat { self == .compact ? 16 : 20 }
}

private struct PageMargins: ViewModifier {
    let edges: Edge.Set
    @Environment(\.horizontalSizeClass) private var width

    func body(content: Content) -> some View {
        content.padding(edges, width.pageMargin)
    }
}
