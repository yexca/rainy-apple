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

    /// The tab bar above a page stands where its title would be. The system then shows it only for a page on top of
    /// another one, below the tab bar and smaller than here.
    private var showsTitle: Bool { tabBar == .topBar }

    func body(content: Content) -> some View {
        content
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
            }
            .navigationTitle(Text(title))
            .toolbar(removing: showsTitle ? .title : nil)
            #if os(iOS)
            // The bar would blur a large title above it.
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }
}
