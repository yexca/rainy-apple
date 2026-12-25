import RainyScreens
import SwiftUI

extension View {
    /// The player around the library: what the system has a place for in the whole window.
    func playerChrome(_ presentation: PlayerPresentation) -> some View {
        modifier(PlayerChrome(presentation: presentation))
    }

    /// The player around a single page: short notices at the bottom, and on the Mac the player and the side panel.
    func playerSurroundings() -> some View {
        // An empty page is no taller than its text, and what stands at the bottom would follow it.
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(PlayerSurroundings())
    }
}

#if os(iOS)
private struct PlayerChrome: ViewModifier {
    @Bindable var presentation: PlayerPresentation
    @Environment(Account.self) private var account
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var transition

    private var hasSong: Bool { account.player.current != nil }

    func body(content: Content) -> some View {
        accessory(content)
            .tabBarMinimizeBehavior(.onScrollDown)
            .fullScreenCover(isPresented: $presentation.isExpanded) {
                NowPlayingView()
                    .navigationTransition(.zoom(sourceID: "player", in: transition))
            }
    }

    @ViewBuilder private func accessory(_ content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: hasSong) { miniPlayer }
        } else {
            content.tabViewBottomAccessory { miniPlayer }
        }
    }

    private var miniPlayer: some View { MiniPlayer(transition: transition, colorScheme: colorScheme) }
}

private struct PlayerSurroundings: ViewModifier {
    func body(content: Content) -> some View {
        content
            .standsCompanion()
            .showsNotices()
    }
}
#else
private struct PlayerChrome: ViewModifier {
    let presentation: PlayerPresentation
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    /// The sidebar, a page, and the panel need this much.
    private var minimumWidth: CGFloat { presentation.showsInspector ? 1000 : 0 }

    func body(content: Content) -> some View {
        content
            .frame(minWidth: minimumWidth)
            .background { WindowWidth(minimum: minimumWidth) }
            .accessibilityHidden(presentation.isExpanded)
            .overlay {
                if presentation.isExpanded {
                    NowPlayingView()
                        // The toolbar is hidden now, so nothing else is in this space.
                        .ignoresSafeArea(.container, edges: .top)
                        // It moves as one, also what comes into it on the way.
                        .geometryGroup()
                        .transition(reducesMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.smooth, value: presentation.isExpanded)
            .toolbarVisibility(presentation.isExpanded ? .hidden : .automatic, for: .windowToolbar)
    }
}

private struct PlayerSurroundings: ViewModifier {
    @Environment(Account.self) private var account
    @Environment(PlayerPresentation.self) private var presentation

    func body(content: Content) -> some View {
        @Bindable var presentation = presentation
        content
            .standsCompanion()
            .safeAreaBar(edge: .bottom) {
                VStack(spacing: 8) {
                    NoticeView()
                    if account.player.current != nil { PlayerBar() }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            // Around the whole library, the panel would push the sidebar out of the window.
            .inspector(isPresented: $presentation.showsInspector) {
                InspectorPanel(presentation: presentation)
                    .inspectorColumnWidth(min: 260, ideal: 320, max: 460)
            }
    }
}
#endif
