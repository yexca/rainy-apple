import RainyAPI

/// How a list can be sorted, in the order of the menu.
public protocol ListSort: Hashable, CaseIterable, Sendable {
    /// The way round that makes sense for this order; the listener can turn it.
    var firstOrder: SortOrder { get }
}

public enum AlbumSort: String, ListSort {
    case recent, name, artist, year, played, frequent, starred, random

    public var firstOrder: SortOrder {
        switch self {
        case .recent, .year, .played, .frequent, .starred: .descending
        case .name, .artist, .random: .ascending
        }
    }

    /// - Parameter seed: Which random order it is. The others do not need one.
    public func query(_ order: SortOrder, seed: UInt32) -> AlbumQuery {
        switch self {
        case .recent: AlbumQuery(sort: .recent, order: order)
        case .name: AlbumQuery(sort: .name, order: order)
        case .artist: AlbumQuery(sort: .artist, order: order)
        case .year: AlbumQuery(sort: .year, order: order)
        case .played: AlbumQuery(sort: .played, order: order)
        case .frequent: AlbumQuery(sort: .frequent, order: order)
        case .starred: AlbumQuery(sort: .starred, order: order)
        case .random: AlbumQuery(sort: .random, seed: seed)
        }
    }
}

public enum SongSort: String, ListSort {
    case title, artist, album, recent, year, duration, frequent, played, starred

    public var firstOrder: SortOrder {
        switch self {
        case .recent, .year, .duration, .frequent, .played, .starred: .descending
        case .title, .artist, .album: .ascending
        }
    }

    public func query(_ order: SortOrder) -> TrackQuery {
        let sort: TrackQuery.Sort = switch self {
        case .title: .title
        case .artist: .artist
        case .album: .album
        case .recent: .recent
        case .year: .year
        case .duration: .duration
        case .frequent: .frequent
        case .played: .played
        case .starred: .starred
        }
        return TrackQuery(sort: sort, order: order)
    }
}
