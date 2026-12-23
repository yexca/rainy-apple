import RainyPlayer
import RainyScreens
import SwiftUI

/// The player over the whole window.
struct NowPlayingView: View {
    @Environment(Account.self) private var account
    @Environment(PlayerPresentation.self) private var presentation
    @State private var size = CGSize.zero
    #if os(macOS)
    @FocusState private var hasKeys: Bool
    #endif

    var body: some View {
        Group {
            if let entry = account.player.current {
                NowPlayingContent(entry: entry, arrangement: .init(size))
            } else {
                ContentUnavailableView("Not Playing", systemImage: "music.note")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) { NowPlayingHeader() }
        .showsNotices()
        .background {
            CoverBackground(cover: account.player.current?.coverArt ?? "")
                #if os(macOS)
                .gesture(WindowDragGesture())
                #endif
        }
        .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
        // The background is always dark, so everything on it is light. The sheet has a background of its own.
        .environment(\.colorScheme, .dark)
        .choosesPlaylists()
        .opensSearchWithKeys()
        .showsSegments()
        .onChange(of: account.player.current == nil) { _, isEmpty in
            if isEmpty { presentation.isExpanded = false }
        }
        #if os(macOS)
        // The keys would still go to the sidebar behind it.
        .focusable()
        .focusEffectDisabled()
        .focused($hasKeys)
        .onAppear { hasKeys = true }
        .onExitCommand { presentation.isExpanded = false }
        #endif
    }
}
