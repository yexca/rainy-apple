import Foundation

/// An album, or a show when `program` is set.
public struct Album: Identifiable, Hashable, Codable, Sendable {
    public var id: EntityID<Album>
    public var name = ""
    public var artist = ""
    public var artistId: EntityID<Artist>?
    public var artists: [ArtistRef] = []
    public var year = 0
    /// `2023-05` or `2023-05-04`; "" when the tags name no month.
    public var releaseDate = ""
    public var genre = ""
    public var compilation = false
    public var program = false
    public var songCount = 0
    public var discCount = 0
    public var duration: TimeInterval = 0
    public var coverArt = ""

    public var starredAt: Date?
    public var rating = 0
    public var playCount = 0
    public var playedAt: Date?
    public var createdAt: Date?

    public init(id: ID) { self.id = id }

    public var isStarred: Bool { starredAt != nil }
}

public struct AlbumDetail: Hashable, Decodable, Sendable {
    public var album: Album
    public var tracks: [Track]
    public var discs: [Int]
    /// Discs without a picture are left out.
    public var discArt: [DiscArt]
    /// `album.coverArt` is a disc's picture because the album has no cover.
    public var coverIsDisc: Bool

    private enum CodingKeys: CodingKey { case tracks, discs, discArt, coverIsDisc }

    public init(from decoder: any Decoder) throws {
        album = try Album(from: decoder)
        let values = try decoder.container(keyedBy: CodingKeys.self)
        tracks = try values.decode([Track].self, forKey: .tracks)
        discs = try values.decode([Int].self, forKey: .discs)
        discArt = try values.decode([DiscArt].self, forKey: .discArt)
        coverIsDisc = try values.decode(Bool.self, forKey: .coverIsDisc)
    }
}

public struct DiscArt: Hashable, Codable, Sendable {
    public var disc = 0
    public var coverArt = ""
}

/// A show with the listener's progress.
public struct ProgramShow: Identifiable, Hashable, Decodable, Sendable {
    public var album: Album
    public var episodes: Int
    /// Episodes with a saved position are not counted.
    public var played: Int
    public var inProgress: Int
    public var latestEpisodeAt: Date?
    public var activityAt: Date?

    private enum CodingKeys: CodingKey { case episodes, played, inProgress, latestEpisodeAt, activityAt }

    public init(from decoder: any Decoder) throws {
        album = try Album(from: decoder)
        let values = try decoder.container(keyedBy: CodingKeys.self)
        episodes = try values.decode(Int.self, forKey: .episodes)
        played = try values.decode(Int.self, forKey: .played)
        inProgress = try values.decode(Int.self, forKey: .inProgress)
        latestEpisodeAt = try values.decodeIfPresent(Date.self, forKey: .latestEpisodeAt)
        activityAt = try values.decodeIfPresent(Date.self, forKey: .activityAt)
    }

    public var id: Album.ID { album.id }
}
