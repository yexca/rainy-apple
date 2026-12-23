import Observation

/// Which favorites the listener looks at. `Navigator` keeps it while the page is open.
@MainActor @Observable
public final class FavoritesModel {
    public enum Column: Hashable, Sendable { case songs, albums, artists }

    public var column = Column.songs

    public init() {}
}
