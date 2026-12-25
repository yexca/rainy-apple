import Foundation

/// One page of a list; `total` counts the whole list.
public struct Page<Item: Decodable & Sendable>: Decodable, Sendable {
    public var items: [Item] = []
    public var total = 0
}

extension Page: Equatable where Item: Equatable {}
extension Page: Hashable where Item: Hashable {}

public struct Genre: Identifiable, Hashable, Codable, Sendable {
    public var id: EntityID<Genre>
    public var name = ""
    public var songCount = 0
    public var albumCount = 0
}

/// A search result; the starred items have the same shape.
public struct SearchResult: Hashable, Codable, Sendable {
    public var artists: [Artist] = []
    public var albums: [Album] = []
    public var tracks: [Track] = []
}

public struct Home: Hashable, Codable, Sendable {
    public struct Stats: Hashable, Codable, Sendable {
        public var tracks = 0
        public var albums = 0
        public var artists = 0
    }

    public var recentlyAdded: [Album] = []
    public var recentlyPlayed: [Album] = []
    public var random: [Album] = []
    public var stats: Stats?
}

public struct RadioStation: Identifiable, Hashable, Codable, Sendable {
    public var id: EntityID<RadioStation>
    public var name = ""
    /// The app connects to the station itself, not through the server.
    public var streamUrl = ""
    public var homepageUrl = ""

    public init(id: ID, name: String, streamUrl: String) {
        self.id = id
        self.name = name
        self.streamUrl = streamUrl
    }
}

public struct Playlist: Identifiable, Hashable, Codable, Sendable {
    public var id: EntityID<Playlist>
    public var name = ""
    public var comment = ""
    public var ownerId: EntityID<User>?
    public var ownerName = ""
    public var `public` = false
    public var songCount = 0
    public var duration: TimeInterval = 0
    public var coverArt = ""
    public var createdAt: Date?
    public var updatedAt: Date?
}

extension Playlist {
    public init(id: ID) { self.init(id: id, name: "") }
}

public struct PlaylistDetail: Hashable, Decodable, Sendable {
    public var playlist: Playlist
    public var tracks: [Track]
    /// The listener may not change it.
    public var readonly: Bool

    private enum CodingKeys: CodingKey { case tracks, readonly }

    public init(from decoder: any Decoder) throws {
        playlist = try Playlist(from: decoder)
        let values = try decoder.container(keyedBy: CodingKeys.self)
        tracks = try values.decode([Track].self, forKey: .tracks)
        readonly = try values.decode(Bool.self, forKey: .readonly)
    }
}
