import Foundation
import RainyAPI
import RainyModel

/// What a list is narrowed down to. The server does that: a list is there only page by page.
public struct ListFilter: Hashable, Sendable {
    public var text: String
    /// The name of a genre.
    public var genre: String?
    /// One year, or the ones of a decade. A song or an album without a year is in none.
    public var years: ClosedRange<Int>?
    public var isStarred: Bool

    public init(text: String = "", genre: String? = nil, years: ClosedRange<Int>? = nil, isStarred: Bool = false) {
        (self.text, self.genre, self.years, self.isStarred) = (text, genre, years, isStarred)
    }

    public var isEmpty: Bool { self == ListFilter() }
}

/// What the server is asked for a list.
public protocol ListQuery: Hashable, Sendable {
    var filter: ListFilter { get }
}

extension AlbumQuery: ListQuery {
    public var filter: ListFilter {
        ListFilter(text: text, genre: genre, years: years(from: fromYear, to: toYear), isStarred: starred)
    }
}

extension TrackQuery: ListQuery {
    public var filter: ListFilter {
        ListFilter(text: text, genre: genre, years: years(from: fromYear, to: toYear), isStarred: starred)
    }
}

private func years(from first: Int?, to last: Int?) -> ClosedRange<Int>? {
    guard let first, let last, first <= last else { return nil }
    return first...last
}

extension ArtistQuery: ListQuery {
    public var filter: ListFilter { ListFilter(text: text, isStarred: starred) }
}

extension Account {
    /// Changes when a list that was loaded before may be out of date.
    public struct ListVersion: Hashable, Sendable {
        var account: Version
        /// nil for a list that a star does not change.
        var stars: Int?
    }

    public func version(for query: some ListQuery) -> ListVersion {
        ListVersion(account: version, stars: query.filter.isStarred ? stars.version : nil)
    }
}

/// Where a genre or a year has to occur to be of use.
public enum GenreUse: Sendable {
    case albums, songs
}

/// The list that the listener chooses a genre for.
@MainActor
public struct GenreChoice: Identifiable {
    public let filter: ListFilterModel
    public let use: GenreUse

    public init(for filter: ListFilterModel, of use: GenreUse) { (self.filter, self.use) = (filter, use) }

    public nonisolated var id: ObjectIdentifier { ObjectIdentifier(filter) }
}

extension [Genre] {
    /// The names of the genres that find something and have the text in their name.
    public func names(for use: GenreUse, matching text: String = "") -> [String] {
        filter { (use == .albums ? $0.albumCount : $0.songCount) > 0 && $0.name.isMatch(for: text) }.map(\.name)
    }
}

extension String {
    /// Whether the text occurs in this one, in any case and with or without accents. An empty one always does.
    func isMatch(for text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
