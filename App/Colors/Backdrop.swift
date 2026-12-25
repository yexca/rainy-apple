import RainyScreens
import SwiftUI

extension View {
    /// Lets the colors of the window show through a page.
    func coverColoredPage() -> some View { modifier(CoverColoredPage()) }

    #if os(macOS)
    /// The same for a window without pages.
    func coverColoredWindow() -> some View { modifier(CoverColoredWindow()) }
    #endif

    #if os(iOS)
    /// Hides what scrolls below the title of a page.
    /// - Parameter andBar: Also below a bar that the page has there.
    func hidesBelowTheTitle(andBar hasBar: Bool = false) -> some View { modifier(HidesBelowTheTitle(hasBar: hasBar)) }
    #endif

    /// The boxes behind the rows of a grouped list.
    func coverColoredRows() -> some View { modifier(CoverColoredRows()) }

    /// For the list of a page that begins with a cover: the colors of the cover glow behind it, and scroll with it.
    /// - Parameter cover: The one of the page. Without one it has no glow, whatever plays.
    func glowsAtTheTop(of cover: String) -> some View { modifier(GlowsAtTheTop(hasCover: !cover.isEmpty)) }
}

/// How far the top of a page is scrolled away.
@Observable
private final class PageTop {
    /// Ends where the glow is out of sight, so that a long list changes nothing any more. nil without a glow.
    var scrolled: CGFloat?
}

private struct CoverColoredPage: ViewModifier {
    @Environment(\.coverPalette) private var palette
    @State private var top = PageTop()

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(palette == nil ? .automatic : .hidden)
            #if os(iOS)
            .hidesBelowTheTitle()
            .containerBackground(for: .navigation) { PageBackdrop(top: top) }
            #else
            // It also reaches below the sidebar.
            .background { PageBackdrop(top: top) }
            .background { ToolbarColors() }
            #endif
            .environment(top)
    }
}

private struct PageBackdrop: View {
    let top: PageTop

    var body: some View {
        ZStack {
            CoverFields()
            CoverGlow(top: top)
        }
    }
}

#if os(iOS)
/// The colors of the page once more, over what scrolls. The system's own soft edge would make the title white when a
/// dark cover passes below, and leave it so over pale colors.
private struct HidesBelowTheTitle: ViewModifier {
    let hasBar: Bool
    @Environment(\.coverPalette) private var palette
    @Environment(\.windowTop) private var windowTop
    @Environment(PageTop.self) private var top: PageTop?
    /// How far the bars reach, with a large title and a search field while they are there.
    @State private var bars = 0.0

    /// The small title and its buttons. A large title is a part of what scrolls.
    private static let titleHeight = 54.0

    private var height: Double { hasBar ? bars : min(bars, windowTop + Self.titleHeight) }
    /// In points. Shorter below a bar, whose controls reach almost to its end.
    private var fade: Double { hasBar ? 10 : 26 }
    /// How much of it is below the bars.
    private static let below = 6.0

    func body(content: Content) -> some View {
        content
            .scrollEdgeEffectHidden(palette != nil, for: .top)
            .onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.top) { bars = $0 }
            .overlay {
                if palette != nil, let top {
                    PageBackdrop(top: top)
                        .mask(alignment: .top) {
                            VStack(spacing: 0) {
                                Color.black.frame(height: max(0, height + Self.below - fade))
                                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                    .frame(height: fade)
                                Spacer(minLength: 0)
                            }
                            .ignoresSafeArea()
                        }
                        .allowsHitTesting(false)
                }
            }
    }
}
#else
/// What scrolls below the title must not disturb it. The toolbar would be a white or black band without this.
///
/// Not a modifier around the page, which would start anew when the first color comes.
private struct ToolbarColors: View {
    @Environment(\.coverPalette) private var palette

    var body: some View {
        if let base = palette.map({ Color($0.base) }) {
            Color.clear.toolbarBackground(band(of: base), for: .windowToolbar)
        }
    }

    private func band(of base: Color) -> LinearGradient {
        LinearGradient(
            stops: [.init(color: base.opacity(0.96), location: 0.65), .init(color: base.opacity(0), location: 1)],
            startPoint: .top, endPoint: .bottom
        )
    }
}

private struct CoverColoredWindow: ViewModifier {
    @Environment(\.coverPalette) private var palette

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(palette == nil ? .automatic : .hidden)
            .background { CoverFields() }
            .background { ToolbarColors() }
    }
}
#endif

private struct GlowsAtTheTop: ViewModifier {
    let hasCover: Bool
    @Environment(PageTop.self) private var top

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { list in
                min(max(list.contentOffset.y + list.contentInsets.top, -CoverGlow.height), CoverGlow.height)
            } action: { _, scrolled in
                top.scrolled = hasCover ? scrolled : nil
            }
            .onDisappear { top.scrolled = nil }
    }
}

private struct CoverColoredRows: ViewModifier {
    @Environment(\.coverPalette) private var palette
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        // Lighter than the page in both appearances, as the system has it.
        content
            .listRowBackground(palette.map { _ in Color.white.opacity(colorScheme == .dark ? 0.06 : 0.5) })
            .labeledContentStyle(QuietValue())
    }
}

private struct QuietValue: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent {
            configuration.content.foregroundStyle(.quiet)
        } label: {
            configuration.label
        }
    }
}

/// The colors of a cover as three soft fields. Without any, it is empty.
private struct CoverFields: View {
    @Environment(\.coverPalette) private var palette

    /// Where each field is, and how far it reaches: the cover's own color at the top, the vivid one below.
    private static let places: [(center: UnitPoint, reach: CGFloat)] = [
        (UnitPoint(x: 0.05, y: 0), 0.95), (UnitPoint(x: 0.95, y: 0.95), 0.95), (UnitPoint(x: 0.95, y: 0.2), 0.7),
    ]

    var body: some View {
        ZStack {
            if let palette {
                ZStack {
                    Color(palette.base)
                    ForEach(palette.fields.indices, id: \.self) { index in
                        let place = Self.places[index]
                        EllipticalGradient(
                            stops: Self.stops(of: Color(palette.fields[index])), center: place.center,
                            startRadiusFraction: 0, endRadiusFraction: place.reach
                        )
                    }
                }
                .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Flat in the middle and at the end, so that no edge shows.
    private static func stops(of color: Color) -> [Gradient.Stop] {
        [0, 0.25, 0.5, 0.75, 1].map { place in
            .init(color: color.opacity(1 - place * place * (3 - 2 * place)), location: place)
        }
    }
}

/// The cover, too blurred to see more than its colors, from the edge of the screen to below the header.
private struct CoverGlow: View {
    let top: PageTop
    @Environment(\.coverPalette) private var palette

    static let height = 560.0
    /// It fades out towards the bottom.
    private static let rows = [1, 0.9, 0.7, 0.35, 0]

    var body: some View {
        ZStack(alignment: .top) {
            if let scrolled = top.scrolled, let colors = palette?.glow {
                mesh(of: colors)
                    // Pulled down, it stays at the edge.
                    .frame(height: Self.height + max(0, -scrolled))
                    .offset(y: -max(0, scrolled))
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// - Parameter colors: Row by row, from the top of the cover.
    private func mesh(of colors: [CoverColor]) -> MeshGradient {
        let side = CoverSeeds.glowSide
        return MeshGradient(
            width: side, height: Self.rows.count,
            points: Self.rows.indices.flatMap { row in
                (0..<side).map { [Float($0) / Float(side - 1), Float(row) / Float(Self.rows.count - 1)] }
            },
            colors: Self.rows.indices.flatMap { row in
                colors[(min(row, side - 1) * side)...].prefix(side).map { Color($0).opacity(Self.rows[row]) }
            }
        )
    }
}
