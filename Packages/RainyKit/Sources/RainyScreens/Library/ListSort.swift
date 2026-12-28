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
    public func query(_ order: SortOrder, seed: UInt32, filter: ListFilter = ListFilter()) -> AlbumQuery {
        let sort: AlbumQuery.Sort = switch self {
        case .recent: .recent
        case .name: .name
        case .artist: .artist
        case .year: .year
        case .played: .played
        case .frequent: .frequent
        case .starred: .starred
        case .random: .random
        }
        return AlbumQuery(
            text: filter.text, sort: sort, order: self == .random ? nil : order, seed: self == .random ? seed : nil,
            genre: filter.genre, fromYear: filter.years?.lowerBound, toYear: filter.years?.upperBound,
            starred: filter.isStarred
        )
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

    public func query(_ order: SortOrder, filter: ListFilter = ListFilter()) -> TrackQuery {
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
        return TrackQuery(
            text: filter.text, sort: sort, order: order, genre: filter.genre,
            fromYear: filter.years?.lowerBound, toYear: filter.years?.upperBound, starred: filter.isStarred
        )
    }
}

public enum ArtistSort: String, ListSort {
    case name, albumCount, songCount, recent, frequent, played

    public var firstOrder: SortOrder { self == .name ? .ascending : .descending }

    public func query(_ order: SortOrder, filter: ListFilter = ListFilter()) -> ArtistQuery {
        let sort: ArtistQuery.Sort = switch self {
        case .name: .name
        case .albumCount: .albumCount
        case .songCount: .songCount
        case .recent: .recent
        case .frequent: .frequent
        case .played: .played
        }
        return ArtistQuery(text: filter.text, sort: sort, order: order, starred: filter.isStarred)
    }
}
