import RainyModel

public enum SortOrder: String, Sendable { case ascending = "asc", descending = "desc" }

/// Program shows and episodes are left out of lists unless asked for. Random order never has them.
public enum ProgramFilter: String, Sendable { case include, only }

// MARK: - Albums

public struct AlbumQuery: Hashable, Sendable {
    public enum Sort: String, CaseIterable, Sendable {
        case name, artist, year, recent, random, played, frequent, starred, rating, songCount, duration
    }

    public var text: String
    public var sort: Sort?
    public var order: SortOrder?
    /// For random order: any number but 0, the same for every page of a list.
    public var seed: UInt32?
    public var artistId: Artist.ID?
    public var genre: String?
    public var fromYear: Int?
    public var toYear: Int?
    public var starred: Bool
    public var programs: ProgramFilter?

    public init(
        text: String = "",
        sort: Sort? = nil,
        order: SortOrder? = nil,
        seed: UInt32? = nil,
        artistId: Artist.ID? = nil,
        genre: String? = nil,
        fromYear: Int? = nil,
        toYear: Int? = nil,
        starred: Bool = false,
        programs: ProgramFilter? = nil
    ) {
        self.text = text
        self.sort = sort
        self.order = order
        self.seed = seed
        self.artistId = artistId
        self.genre = genre
        self.fromYear = fromYear
        self.toYear = toYear
        self.starred = starred
        self.programs = programs
    }
}

extension Endpoint where Response == Page<Album> {
    /// `limit` is at most 1,000.
    public static func albums(_ query: AlbumQuery = AlbumQuery(), offset: Int = 0, limit: Int = 50) -> Self {
        Self("albums", query: [
            "q": query.text,
            "sort": query.sort?.rawValue,
            "order": query.order?.rawValue,
            "seed": query.seed.map(String.init),
            "artistId": query.artistId?.rawValue,
            "genre": query.genre,
            "fromYear": query.fromYear.map(String.init),
            "toYear": query.toYear.map(String.init),
            "starred": query.starred ? "true" : nil,
            "programs": query.programs?.rawValue,
            "offset": String(offset),
            "limit": String(limit),
        ])
    }
}

extension Endpoint where Response == AlbumDetail {
    public static func album(_ id: Album.ID) -> Self { Self("albums", id.rawValue) }
}

// MARK: - Artists

public struct ArtistQuery: Hashable, Sendable {
    public enum Sort: String, CaseIterable, Sendable {
        case name, albumCount, songCount, played, frequent, random, recent
    }

    public var text: String
    public var sort: Sort?
    public var order: SortOrder?
    /// For random order: any number but 0, the same for every page of a list.
    public var seed: UInt32?
    /// Also artists without an album of their own.
    public var all: Bool
    public var starred: Bool

    public init(
        text: String = "",
        sort: Sort? = nil,
        order: SortOrder? = nil,
        seed: UInt32? = nil,
        all: Bool = false,
        starred: Bool = false
    ) {
        self.text = text
        self.sort = sort
        self.order = order
        self.seed = seed
        self.all = all
        self.starred = starred
    }
}

extension Endpoint where Response == Page<Artist> {
    /// `limit` is at most 1,000.
    public static func artists(_ query: ArtistQuery = ArtistQuery(), offset: Int = 0, limit: Int = 50) -> Self {
        Self("artists", query: [
            "q": query.text,
            "sort": query.sort?.rawValue,
            "order": query.order?.rawValue,
            "seed": query.seed.map(String.init),
            "all": query.all ? "true" : nil,
            "starred": query.starred ? "true" : nil,
            "offset": String(offset),
            "limit": String(limit),
        ])
    }
}

extension Endpoint where Response == [ArtistLetter] {
    /// The letters of the same list sorted by name. The query's `sort` and `seed` do not matter.
    public static func artistIndex(_ query: ArtistQuery = ArtistQuery()) -> Self {
        Self("artists", "index", query: [
            "q": query.text,
            "order": query.order?.rawValue,
            "all": query.all ? "true" : nil,
            "starred": query.starred ? "true" : nil,
        ])
    }
}

extension Endpoint where Response == ArtistDetail {
    public static func artist(_ id: Artist.ID) -> Self { Self("artists", id.rawValue) }
}

// MARK: - Tracks

public struct TrackQuery: Hashable, Sendable {
    public enum Sort: String, CaseIterable, Sendable {
        case title, artist, album, albumArtist, year, duration, recent, updated, played, frequent, rating, starred
        case random, path, track, size, bitrate, suffix
    }

    public var text: String
    public var sort: Sort?
    public var order: SortOrder?
    /// For random order: any number but 0, the same for every page of a list.
    public var seed: UInt32?
    public var albumId: Album.ID?
    public var artistId: Artist.ID?
    public var genre: String?
    public var fromYear: Int?
    public var toYear: Int?
    public var starred: Bool
    public var programs: ProgramFilter?

    public init(
        text: String = "",
        sort: Sort? = nil,
        order: SortOrder? = nil,
        seed: UInt32? = nil,
        albumId: Album.ID? = nil,
        artistId: Artist.ID? = nil,
        genre: String? = nil,
        fromYear: Int? = nil,
        toYear: Int? = nil,
        starred: Bool = false,
        programs: ProgramFilter? = nil
    ) {
        self.text = text
        self.sort = sort
        self.order = order
        self.seed = seed
        self.albumId = albumId
        self.artistId = artistId
        self.genre = genre
        self.fromYear = fromYear
        self.toYear = toYear
        self.starred = starred
        self.programs = programs
    }
}

extension Endpoint where Response == Page<Track> {
    /// `limit` is at most 1,000.
    public static func tracks(_ query: TrackQuery = TrackQuery(), offset: Int = 0, limit: Int = 50) -> Self {
        Self("tracks", query: [
            "q": query.text,
            "sort": query.sort?.rawValue,
            "order": query.order?.rawValue,
            "seed": query.seed.map(String.init),
            "albumId": query.albumId?.rawValue,
            "artistId": query.artistId?.rawValue,
            "genre": query.genre,
            "fromYear": query.fromYear.map(String.init),
            "toYear": query.toYear.map(String.init),
            "starred": query.starred ? "true" : nil,
            "programs": query.programs?.rawValue,
            "offset": String(offset),
            "limit": String(limit),
        ])
    }

    /// These tracks in this order, without the ones that are gone. Ask for about 100 at a time: they are part of the
    /// URL, whose length proxies limit.
    public static func tracks(ids: [Track.ID]) -> Self {
        Self("tracks", query: ["ids": ids.map(\.rawValue).joined(separator: ","), "limit": String(ids.count)])
    }
}

extension Endpoint where Response == Track {
    public static func track(_ id: Track.ID) -> Self { Self("tracks", id.rawValue) }
}

extension Endpoint where Response == [Track] {
    /// At most 500 songs.
    public static func randomTracks(
        size: Int = 50,
        genre: String? = nil,
        fromYear: Int? = nil,
        toYear: Int? = nil
    ) -> Self {
        Self("random", query: [
            "size": String(size),
            "genre": genre,
            "fromYear": fromYear.map(String.init),
            "toYear": toYear.map(String.init),
        ])
    }
}

// MARK: - More ways to browse

extension Endpoint where Response == Home {
    /// The random albums stay for an hour unless `reshuffle` asks for others.
    public static func home(reshuffle: Bool = false) -> Self {
        Self("home", query: ["reshuffle": reshuffle ? "true" : nil])
    }
}

extension Endpoint where Response == [Genre] {
    public static var genres: Self { Self("genres") }
}

extension Endpoint where Response == SearchResult {
    /// Each limit is at most 500.
    public static func search(_ text: String, artists: Int = 6, albums: Int = 12, tracks: Int = 30) -> Self {
        Self("search", query: [
            "q": text,
            "artists": String(artists),
            "albums": String(albums),
            "tracks": String(tracks),
        ])
    }

    /// Everything the user starred, newest first.
    public static var starred: Self { Self("starred") }
}

extension Endpoint where Response == [ProgramShow] {
    public static var programs: Self { Self("programs") }
}

extension Endpoint where Response == [RadioStation] {
    public static var radios: Self { Self("radios") }
}
