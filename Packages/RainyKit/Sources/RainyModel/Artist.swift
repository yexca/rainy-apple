import Foundation

public struct Artist: Identifiable, Hashable, Codable, Sendable {
    public var id: EntityID<Artist>
    public var name = ""
    /// `A`–`Z` or `#`.
    public var indexKey = ""
    public var albumCount = 0
    public var songCount = 0
    public var coverArt = ""

    public var starredAt: Date?
    public var rating = 0
    public var playCount = 0
    public var playedAt: Date?

    public init(id: ID) { self.id = id }

    public var isStarred: Bool { starredAt != nil }
}

/// One letter of the artist list sorted by name, with the list offset of its first artist.
public struct ArtistLetter: Hashable, Codable, Sendable {
    public var key = ""
    public var count = 0
    public var offset = 0
}

public struct ArtistDetail: Hashable, Decodable, Sendable {
    public var artist: Artist
    public var albums: [Album]
    public var appearsOn: [Album]
    /// Albums of the groups the artist is a member of.
    public var groupAlbums: [Album]
    public var programs: [Album]
    public var topTracks: [Track]
    public var members: [ArtistMember]
    public var memberOf: [ArtistMember]
    /// Set when other names are merged into this artist.
    public var names: ArtistAliases?

    private enum CodingKeys: CodingKey {
        case albums, appearsOn, groupAlbums, programs, topTracks, members, memberOf, names
    }

    public init(from decoder: any Decoder) throws {
        artist = try Artist(from: decoder)
        let values = try decoder.container(keyedBy: CodingKeys.self)
        albums = try values.decode([Album].self, forKey: .albums)
        appearsOn = try values.decode([Album].self, forKey: .appearsOn)
        groupAlbums = try values.decode([Album].self, forKey: .groupAlbums)
        programs = try values.decode([Album].self, forKey: .programs)
        topTracks = try values.decode([Track].self, forKey: .topTracks)
        members = try values.decode([ArtistMember].self, forKey: .members)
        memberOf = try values.decode([ArtistMember].self, forKey: .memberOf)
        names = try values.decodeIfPresent(ArtistAliases.self, forKey: .names)
    }
}

/// A member of a group, or a group of a member.
public struct ArtistMember: Identifiable, Hashable, Decodable, Sendable {
    public var artist: Artist
    /// False when the listener can see none of their songs: only the id and name are set, and there is no page to open.
    public var hasPage: Bool

    private enum CodingKeys: CodingKey { case hasPage }

    public init(from decoder: any Decoder) throws {
        artist = try Artist(from: decoder)
        hasPage = try decoder.container(keyedBy: CodingKeys.self).decode(Bool.self, forKey: .hasPage)
    }

    public var id: Artist.ID { artist.id }
}

public struct ArtistAliases: Hashable, Codable, Sendable {
    public var name = ""
    public var aliases: [String] = []
    /// The name the artist is shown with.
    public var display = ""
}
