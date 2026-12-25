import Foundation

/// A song, or an episode when `program` is set.
///
/// Property names are the server's JSON names. Fields a listening client has no use for are left out.
public struct Track: Identifiable, Hashable, Codable, Sendable {
    public var id: EntityID<Track>
    public var title = ""
    /// Every artist as one text; `artists` lists them.
    public var artist = ""
    public var album = ""
    public var albumArtist = ""
    public var albumId: EntityID<Album>?
    public var artistId: EntityID<Artist>?
    public var albumArtistId: EntityID<Artist>?
    public var artists: [ArtistRef] = []
    public var albumArtists: [ArtistRef] = []
    public var trackNumber = 0
    public var discNumber = 0
    public var discSubtitle = ""
    public var year = 0
    /// The file's date tag as it is, often more exact than `year`; "" without one.
    public var date = ""
    public var genres: [String] = []
    public var composer = ""

    /// Seconds; 0 when unknown.
    public var duration: TimeInterval = 0
    /// Lower-case file extension without the dot.
    public var suffix = ""
    public var codec = ""
    public var contentType = ""
    /// kbit/s; 0 when unknown.
    public var bitrate = 0
    public var sampleRate = 0
    public var bitDepth = 0
    public var channels = 0
    /// Bytes.
    public var size: Int64 = 0
    /// Path in its library, for display only.
    public var path = ""

    /// ReplayGain tags: gains in dB, peaks with 1 as full scale.
    public var rgTrackGain: Double?
    public var rgTrackPeak: Double?
    public var rgAlbumGain: Double?
    public var rgAlbumPeak: Double?

    /// Id for the cover endpoint; "" without a cover.
    public var coverArt = ""
    /// Embedded lyrics or an `.lrc` file next to the track.
    public var hasLyrics = false
    /// The file is gone; the track cannot be played.
    public var missing = false
    /// Spoken word in a program folder: resumes where it stopped, and stays out of mixes.
    public var program = false
    /// Songs a CUE sheet marks inside the file.
    public var segmentCount = 0

    public var starredAt: Date?
    /// 1–5; 0 without a rating.
    public var rating = 0
    public var playCount = 0
    public var playedAt: Date?
    public var createdAt: Date?
    public var updatedAt: Date?

    public init(id: ID) { self.id = id }

    public var isStarred: Bool { starredAt != nil }
    /// Whether the file says how loud it is. Of any other, the server measures it.
    public var hasReplayGain: Bool { rgTrackGain != nil || rgAlbumGain != nil }
}

public struct ArtistRef: Hashable, Codable, Sendable {
    public var id: EntityID<Artist>
    public var name = ""

    public init(id: EntityID<Artist>, name: String) {
        self.id = id
        self.name = name
    }
}

/// A song a CUE sheet marks inside a track's file.
public struct TrackSegment: Hashable, Codable, Sendable {
    /// 1-based.
    public var position = 0
    /// Milliseconds from the start of the file.
    public var startMs: Int64 = 0
    public var endMs: Int64 = 0
    /// "" when the sheet has none.
    public var title = ""
    public var artist = ""

    public init(position: Int, startMs: Int64, endMs: Int64, title: String = "", artist: String = "") {
        self.position = position
        self.startMs = startMs
        self.endMs = endMs
        self.title = title
        self.artist = artist
    }

    /// Seconds from the start of the file.
    public var start: TimeInterval { Double(startMs) / 1000 }
    public var end: TimeInterval { Double(endMs) / 1000 }
}
