import Foundation
import RainyModel

extension Endpoint where Response == ServerQueue {
    public static var queue: Self { Self("queue") }
}

extension Endpoint where Response == Void {
    public static func saveQueue(_ queue: ServerQueueUpdate) -> Self { Self("queue", method: .put, body: queue) }
}

extension Endpoint where Response == [TrackSegment] {
    /// The songs a CUE sheet marks in a track.
    public static func segments(of track: Track.ID) -> Self { Self("tracks", track.rawValue, "segments") }
}

extension Endpoint where Response == Lyrics {
    public static func lyrics(of track: Track.ID) -> Self { Self("lyrics", track.rawValue) }
}

extension Endpoint where Response == Loudness {
    /// The first request for a file measures it, which the server lets take 5 minutes.
    public static func loudness(of track: Track.ID) -> Self { Self("loudness", track.rawValue, patience: 330) }
}

// MARK: - Bookmarks

extension Endpoint where Response == [Bookmark] {
    /// Only tracks with a bookmark are in the answer. Ask for about 100 at a time: they are part of the URL, whose
    /// length proxies limit.
    public static func bookmarks(of tracks: [Track.ID]) -> Self {
        Self("bookmarks", query: ["trackIds": tracks.map(\.rawValue).joined(separator: ",")])
    }
}

extension Endpoint where Response == Bookmark {
    public static func setBookmark(_ track: Track.ID, positionMs: Int64) -> Self {
        Self("bookmarks", track.rawValue, method: .put, body: BookmarkPosition(positionMs: positionMs))
    }
}

extension Endpoint where Response == Void {
    /// Succeeds without a bookmark too.
    public static func removeBookmark(_ track: Track.ID) -> Self {
        Self("bookmarks", track.rawValue, method: .delete)
    }
}

private struct BookmarkPosition: Encodable {
    let positionMs: Int64
}

// MARK: - Plays

extension Endpoint where Response == Void {
    /// - Parameter player: What the app calls itself in the list of listeners; at most 64 bytes.
    public static func nowPlaying(_ track: Track.ID, player: String) -> Self {
        Self("scrobble", method: .post, body: Scrobble(trackId: track, submission: false, time: nil, player: player))
    }

    /// Records a play. Sending it twice records it twice.
    /// - Parameter player: What the app calls itself in the listening history; at most 64 bytes.
    public static func scrobble(_ track: Track.ID, startedAt: Date, player: String) -> Self {
        let time = startedAt.millisecondsSince1970
        return Self("scrobble", method: .post, body: Scrobble(
            trackId: track, submission: true, time: time, player: player
        ))
    }
}

private struct Scrobble: Encodable {
    let trackId: Track.ID
    let submission: Bool
    let time: Int64?
    let player: String
}

// MARK: - Stars and ratings

/// What can be starred and rated.
public protocol Annotatable: Sendable {
    /// The server's name for the kind.
    static var annotationType: String { get }
}

extension Track: Annotatable { public static var annotationType: String { "track" } }
extension Album: Annotatable { public static var annotationType: String { "album" } }
extension Artist: Annotatable { public static var annotationType: String { "artist" } }

extension Endpoint where Response == Void {
    /// At most 1,000 at a time.
    public static func star<Item: Annotatable>(_ items: [EntityID<Item>], _ starred: Bool) -> Self {
        star(type: Item.annotationType, items.map(\.rawValue), starred)
    }

    /// - Parameter type: An `annotationType`.
    public static func star(type: String, _ ids: [String], _ starred: Bool) -> Self {
        Self("star", method: .post, body: Star(type: type, ids: ids, starred: starred))
    }

    /// 1–5; 0 removes the rating.
    public static func rate<Item: Annotatable>(_ item: EntityID<Item>, _ rating: Int) -> Self {
        Self("rating", method: .post, body: Rating(type: Item.annotationType, id: item, rating: rating))
    }
}

private struct Star: Encodable {
    let type: String
    let ids: [String]
    let starred: Bool
}

private struct Rating<Item>: Encodable {
    let type: String
    let id: EntityID<Item>
    let rating: Int
}
