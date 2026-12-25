import RainyAPI
import RainyScreens
import SwiftUI

extension View {
    /// Finds the colors of a window: those of the page in front, or else of the song that plays.
    /// - Parameter page: The page in front, if it is one of the library.
    func followsCovers(_ colors: WindowColors, page: Destination?) -> some View {
        modifier(FollowsCovers(colors: colors, page: page))
    }

    /// What is inside has the colors of the window. Outside, only the accent color is the same.
    func showsColors(of colors: WindowColors) -> some View { modifier(ShowsColors(colors: colors)) }

    /// Tells the window which cover this page has.
    /// - Parameters:
    ///   - cover: nil as long as the page is on its way.
    ///   - error: Why there is no page to show.
    func notesCover(_ cover: String?, of page: Destination, error: APIError?) -> some View {
        modifier(NotesCover(cover: cover, page: page, hasFailed: error != nil))
    }
}

extension Animation {
    /// Colors glide to the ones of the next cover. When the next one comes earlier, they go on from where they are.
    static let coverColors = Animation.easeInOut(duration: 0.6)
}

private struct FollowsCovers: ViewModifier {
    let colors: WindowColors
    let page: Destination?
    @Environment(AppModel.self) private var app
    @Environment(Account.self) private var account
    @Environment(CoverStore.self) private var covers
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private struct Request: Hashable {
        let choice: WindowColors.Choice
        /// A cover that could not be loaded is asked for again.
        let version: Account.Version
    }

    /// Who asks for more contrast or for less transparency gets the usual look.
    private var isImmersive: Bool { app.look.isImmersive && contrast == .standard && !reducesTransparency }
    private var choice: WindowColors.Choice {
        isImmersive ? colors.choice(on: page, playing: account.player.current?.coverArt) : .plain
    }

    func body(content: Content) -> some View {
        let palette = colors.palette(isDark: colorScheme == .dark)
        content
            .tint(CoverAccent(colors).map { Color($0) })
            .environment(\.coverFill, palette?.fill.map { Color($0) })
            .animation(reducesMotion ? nil : .coverColors, value: colors.seeds)
            .task(id: Request(choice: choice, version: account.version)) {
                await colors.follow(choice) { await account.seeds(of: $0, in: covers) }
            }
    }
}

private struct ShowsColors: ViewModifier {
    let colors: WindowColors
    @Environment(\.colorScheme) private var colorScheme
    @State private var windowTop = 0.0

    func body(content: Content) -> some View {
        content
            .environment(\.coverPalette, colors.palette(isDark: colorScheme == .dark))
            .environment(\.windowTop, windowTop)
            .onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.top) { windowTop = $0 }
    }
}

private struct NotesCover: ViewModifier {
    let cover: String?
    let page: Destination
    let hasFailed: Bool
    @Environment(WindowColors.self) private var colors

    private struct Known: Equatable {
        let cover: String?
        let hasFailed: Bool
    }

    func body(content: Content) -> some View {
        content.onChange(of: Known(cover: cover, hasFailed: hasFailed), initial: true) { _, known in
            if known.cover != nil || known.hasFailed { colors.note(known.cover, of: page) }
        }
    }
}
