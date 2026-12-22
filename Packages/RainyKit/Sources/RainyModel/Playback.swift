import Foundation

/// The play queue the server keeps for the user, shared with the web player and Subsonic apps.
public struct ServerQueue: Hashable, Decodable, Sendable {
    public var trackIds: [Track.ID] = []
    /// Segment position of each entry; 0 is the whole track.
    public var segments: [Int] = []
    public var currentId: Track.ID?
    /// Index in `trackIds`; -1 without a current entry.
    public var currentIndex = 0
    /// Position in the file, also when the entry is a segment.
    public var positionMs: Int64 = 0
    /// Client name of the last writer.
    public var changedBy = ""
    public var updatedAt: Date?
    /// The playable tracks of `trackIds`; ids whose file is missing or that are unknown have none.
    public var tracks: [Track] = []

    public init() {}
}

/// What the app saves of its queue. At most 10,000 entries.
public struct ServerQueueUpdate: Hashable, Encodable, Sendable {
    public var trackIds: [Track.ID]
    /// One position per track id.
    public var segments: [Int]
    public var currentId: Track.ID?
    public var currentIndex: Int?
    public var positionMs: Int64

    public init(trackIds: [Track.ID], segments: [Int], currentId: Track.ID?, currentIndex: Int?, positionMs: Int64) {
        self.trackIds = trackIds
        self.segments = segments
        self.currentId = currentId
        self.currentIndex = currentIndex
        self.positionMs = positionMs
    }
}

/// Where the listener stopped in a track, shared with Subsonic apps.
public struct Bookmark: Hashable, Codable, Sendable {
    public var trackId: Track.ID
    public var positionMs: Int64 = 0
    public var comment = ""
    public var createdAt: Date?
    public var updatedAt: Date?
}

/// What the server transcodes to.
public enum StreamFormat: String, Codable, CaseIterable, Sendable { case mp3, aac, opus }

/// Loudness the server measured, in ReplayGain terms: dB to -18 LUFS, and the true peak with 1 as full scale.
public struct Loudness: Hashable, Codable, Sendable {
    public var gain: Double = 0
    public var peak: Double = 0

    public init(gain: Double, peak: Double) {
        self.gain = gain
        self.peak = peak
    }
}

public struct Lyrics: Hashable, Codable, Sendable {
    public struct Line: Hashable, Codable, Sendable {
        /// Milliseconds, with the file's own offset applied; -1 without a time.
        public var start: Int64 = 0
        public var text = ""
    }

    public struct Source: OpenCode {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let lrc = Source(rawValue: "lrc")
        public static let embedded = Source(rawValue: "embedded")
        public static let none = Source(rawValue: "none")
    }

    public var synced = false
    public var lines: [Line] = []
    public var source = Source.none
    /// The text as it is in the file.
    public var raw = ""
    public var lang = ""
}

public struct NowPlayingEntry: Hashable, Codable, Sendable {
    public var userId: EntityID<User>
    public var username = ""
    public var trackId: Track.ID
    public var player = ""
    public var since: Date?
}
