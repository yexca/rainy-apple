import RainyScreens
import SwiftUI

extension View {
    /// Keeps the mascot's companion of this window up to date. Its pages show her with `standsCompanion()`.
    /// - Parameter isNarrow: There is no room for her.
    func hasCompanion(isNarrow: Bool) -> some View { modifier(HasCompanion(isNarrow: isNarrow)) }

    /// Shows her at the bottom right of a page, above the player and below everything that covers the page.
    /// What scrolls on the page ends with a `CompanionRoom`.
    func standsCompanion() -> some View { modifier(StandsCompanion()) }
}

/// The last thing on a page that scrolls: its end can move out from under the companion.
///
/// This is content and not a margin, because a Mac app gets no clicks where a scroll view has a margin.
struct CompanionRoom: View {
    @Environment(Companion.self) private var companion: Companion?

    var body: some View {
        if companion != nil {
            Color.clear
                .frame(height: CompanionView.height + 16)
                .listRowSeparator(.hidden)
                .accessibilityHidden(true)
        }
    }
}

private struct HasCompanion: ViewModifier {
    let isNarrow: Bool
    @Environment(AppModel.self) private var app
    @Environment(Account.self) private var account
    @State private var companion = Companion()

    private var isShown: Bool { !isNarrow && app.mascot.showsCompanion }

    func body(content: Content) -> some View {
        content
            .environment(isShown ? companion : nil)
            .onChange(of: account.player.isPlaying, initial: true) { _, isPlaying in
                companion.follow(isPlaying: isPlaying, at: .now)
            }
            .task(id: companion.nextChange) {
                while !Task.isCancelled, let next = companion.nextChange {
                    // Never without a pause, whatever happens to the clock.
                    try? await Task.sleep(for: .seconds(max(0.1, next.timeIntervalSinceNow)))
                    companion.update(at: .now)
                }
            }
    }
}

private struct StandsCompanion: ViewModifier {
    @Environment(Companion.self) private var companion: Companion?
    @Environment(Account.self) private var account
    @State private var hasKeyboard = false

    private var shown: Companion? { hasKeyboard ? nil : companion }

    /// The pictures end in a straight line, which has to be behind the player or at the edge of the window.
    private var hasPlayer: Bool {
        #if os(iOS)
        // Before iOS 26.1, the player is there without a song too.
        if #unavailable(iOS 26.1) { return true }
        #endif
        return account.player.current != nil
    }

    #if os(macOS)
    // The notices above the player do not move her.
    private let isMeasuredFromWindow = true
    private var depth: CGFloat { hasPlayer ? 60 : 0 }
    #else
    /// The system knows where the player is and leaves 8 points above it.
    private var isMeasuredFromWindow: Bool { !hasPlayer }
    private var depth: CGFloat { hasPlayer ? -14 : 0 }
    #endif

    func body(content: Content) -> some View {
        content
            .overlay {
                if let shown {
                    CompanionView(companion: shown)
                        .padding(.bottom, depth)
                        .padding(.trailing, 56)
                        // Fills the page, or it would only move by half of the safe area.
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .ignoresSafeArea(.container, edges: isMeasuredFromWindow ? .bottom : [])
                }
            }
            #if os(iOS)
            // Only the keyboard takes this much, and it covers her place.
            .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.bottom > 200 } action: { hasKeyboard = $0 }
            #endif
    }
}
