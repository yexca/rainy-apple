import RainyScreens
import SwiftUI

extension View {
    /// Gives the player the colors of its cover, whatever the look of the rest is.
    func playerColors() -> some View { modifier(PlayerColors()) }

    /// Finds the colors of the song before the player opens, which would show others first.
    func preparesPlayerColors() -> some View { modifier(PreparesPlayerColors()) }
}

private struct ColorsRequest: Hashable {
    let cover: String
    /// A cover that could not be loaded is asked for again.
    let version: Account.Version
}

private struct PreparesPlayerColors: ViewModifier {
    @Environment(Account.self) private var account
    @Environment(CoverStore.self) private var covers

    func body(content: Content) -> some View {
        let cover = account.player.current?.coverArt ?? ""
        content.task(id: ColorsRequest(cover: cover, version: account.version)) {
            if !cover.isEmpty { _ = await account.seeds(of: cover, in: covers) }
        }
    }
}

private struct PlayerColors: ViewModifier {
    @Environment(Account.self) private var account
    @Environment(CoverStore.self) private var covers
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// The ones of the song before stay until the next are there.
    @State private var latest: CoverSeeds?

    private var cover: String { account.player.current?.coverArt ?? "" }

    func body(content: Content) -> some View {
        let palette = CoverPalette.player(latest ?? account.coverSeeds[cover])
        content
            .background {
                FlowingBackdrop(palette: palette)
                    #if os(macOS)
                    .gesture(WindowDragGesture())
                    #endif
            }
            .environment(\.coverPalette, palette)
            .tint(Color(palette.accent))
            .task(id: ColorsRequest(cover: cover, version: account.version)) {
                let seeds = cover.isEmpty ? nil : await account.seeds(of: cover, in: covers)
                guard !Task.isCancelled else { return }
                withAnimation(reducesMotion ? nil : .coverColors) { latest = seeds }
            }
    }
}
