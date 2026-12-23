import Foundation

/// One entry of the listening history. The names stay when the track is gone.
public struct Play: Identifiable, Hashable, Decodable, Sendable {
    public var id: Int64 = 0
    public var trackId: Track.ID?
    /// When it started.
    public var playedAt: Date?
    /// The app it was played with.
    public var client = ""
    public var title = ""
    public var artist = ""
    public var album = ""
    public var albumArtist = ""
    public var artistId: Artist.ID?
    public var albumId: Album.ID?
    public var duration: TimeInterval = 0
    public var track: Track?
}

public struct ListeningReport: Hashable, Decodable, Sendable {
    public struct Totals: Hashable, Decodable, Sendable {
        public var plays = 0
        public var duration: TimeInterval = 0
        public var tracks = 0
        public var artists = 0
        public var albums = 0

        public init() {}
    }

    public struct Bucket: OpenCode {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let hour = Bucket(rawValue: "hour")
        public static let day = Bucket(rawValue: "day")
        public static let week = Bucket(rawValue: "week")
        public static let month = Bucket(rawValue: "month")
    }

    public struct Interval: Hashable, Decodable, Sendable {
        public var start: Date?
        public var plays = 0
        public var duration: TimeInterval = 0
    }

    public struct TopEntry: Hashable, Decodable, Sendable {
        /// Of the kind the list is about; genres and apps use their name.
        public var id = ""
        public var name = ""
        public var artist = ""
        public var plays = 0
        public var duration: TimeInterval = 0
        public var coverArt = ""
        /// False when it is no longer in the library.
        public var available = false
        /// Top tracks only.
        public var track: Track?
    }

    public var from: Date?
    public var to: Date?
    public var tz = ""
    public var bucket = Bucket.day
    public var firstPlayAt: Date?
    public var totals: Totals?
    /// The period of the same length just before; nil for all time.
    public var previous: Totals?
    public var newTracks = 0
    public var newArtists = 0
    public var activeDays = 0
    public var longestStreak = 0
    public var timeline: [Interval] = []
    /// Plays by weekday (0 is Monday) and hour.
    public var clock: [[Int]] = []
    public var topArtists: [TopEntry] = []
    public var topAlbums: [TopEntry] = []
    public var topTracks: [TopEntry] = []
    public var topGenres: [TopEntry] = []
    public var clients: [TopEntry] = []
}

/// The same songs all day.
public struct DailyMix: Hashable, Codable, Sendable {
    /// `YYYY-MM-DD`.
    public var date = ""
    public var tracks: [Track] = []
}

/// The same songs from Monday to Sunday.
public struct WeeklyMix: Hashable, Codable, Sendable {
    /// The Monday, `YYYY-MM-DD`.
    public var week = ""
    public var tracks: [Track] = []
}

/// Song shelves of the home page; a song is on one of them only.
public struct SongPicks: Hashable, Decodable, Sendable {
    public struct Reason: Hashable, Decodable, Sendable {
        public struct Kind: OpenCode {
            public let rawValue: String
            public init(rawValue: String) { self.rawValue = rawValue }

            public static let newArtist = Kind(rawValue: "newArtist")
            public static let rareArtist = Kind(rawValue: "rareArtist")
            public static let newGenre = Kind(rawValue: "newGenre")
            public static let rareGenre = Kind(rawValue: "rareGenre")
        }

        public var kind = Kind.newArtist
        /// The genre of a genre reason, else "".
        public var name = ""
    }

    public var quick: [Track] = []
    public var tryNew: [Track] = []
    public var onRepeat: [Track] = []
    public var rediscover: [Track] = []
    /// Why a song was picked. Songs without a reason are left out.
    public var reasons: [Track.ID: Reason]?
}
