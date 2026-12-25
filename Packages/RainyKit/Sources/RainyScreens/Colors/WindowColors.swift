import Observation

/// Which cover gives a window its colors: the one of the page in front, or else the one of the song that plays.
@MainActor @Observable
public final class WindowColors {
    public enum Choice: Hashable, Sendable {
        /// The page in front does not know its cover yet. What is on the screen stays, so that it changes only once.
        case undecided
        /// The app looks as usual.
        case plain
        case cover(String)
    }

    /// What the colors on the screen are made from. nil while the app looks as usual.
    public private(set) var seeds: CoverSeeds? {
        didSet {
            light = seeds.map { CoverPalette($0, isDark: false) }
            dark = seeds.map { CoverPalette($0, isDark: true) }
        }
    }
    private var light: CoverPalette?
    private var dark: CoverPalette?

    /// A page that the listener comes back to has its colors at once.
    private var covers: [Destination: String] = [:]
    @ObservationIgnored private var latest = Choice.plain

    public init() {}

    /// nil while the app looks as usual.
    public func palette(isDark: Bool) -> CoverPalette? { isDark ? dark : light }

    /// A page tells its cover when it knows it.
    /// - Parameter cover: nil when the page could not be loaded, and empty when it has none.
    public func note(_ cover: String?, of page: Destination) {
        covers[page] = cover ?? ""
    }

    /// - Parameters:
    ///   - page: The page in front.
    ///   - playing: The cover of what plays. nil when nothing does.
    public func choice(on page: Destination?, playing: String?) -> Choice {
        if let page, page.hasCover {
            guard let cover = covers[page] else { return .undecided }
            // One without a cover is like any other page.
            if !cover.isEmpty { return .cover(cover) }
        }
        guard let playing, !playing.isEmpty else { return .plain }
        return .cover(playing)
    }

    /// Takes the colors of what was chosen, unless something else was chosen while its cover was on its way.
    /// - Parameter look: Finds the colors of a cover. nil when there is no picture.
    public func follow(_ choice: Choice, _ look: (String) async -> CoverSeeds?) async {
        latest = choice
        switch choice {
        case .undecided: break
        case .plain: seeds = nil
        case .cover(let cover):
            let found = await look(cover)
            if latest == choice, seeds != found { seeds = found }
        }
    }
}

private extension Destination {
    var hasCover: Bool {
        switch self {
        case .album, .artist, .playlist, .download: true
        case .section, .mix, .recap: false
        }
    }
}
