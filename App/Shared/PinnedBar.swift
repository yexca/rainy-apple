import RainyScreens
import SwiftUI

extension View {
    /// The title of a page, and a bar that stays above it while it scrolls.
    func pinnedBar(_ title: LocalizedStringResource, @ViewBuilder content: () -> some View) -> some View {
        modifier(PinnedBar(title: title, bar: content()))
    }
}

private struct PinnedBar<Bar: View>: ViewModifier {
    let title: LocalizedStringResource
    let bar: Bar
    @Environment(\.tabBarPlacement) private var tabBar
    #if os(iOS)
    @Environment(\.coverPalette) private var palette
    @Environment(\.colorScheme) private var scheme
    #endif

    /// The tab bar above a page stands where its title would be. The system then shows it only for a page on top of
    /// another one, below the tab bar and smaller than here.
    private var showsTitle: Bool { tabBar == .topBar }

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            // The page does it for its title only, and above the bar.
            .hidesBelowTheTitle(andBar: true)
            #endif
            .safeAreaBar(edge: .top) {
                VStack(spacing: 0) {
                    if showsTitle {
                        Text(title)
                            .font(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .pageMargins(.horizontal)
                            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    }
                    bar
                }
                #if os(iOS)
                // The system would make it light or dark by the covers that pass below.
                .transformEnvironment(\.colorScheme) { if palette != nil { $0 = scheme } }
                #endif
            }
            .navigationTitle(Text(title))
            .toolbar(removing: showsTitle ? .title : nil)
            #if os(iOS)
            // The bar would blur a large title above it.
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }
}
