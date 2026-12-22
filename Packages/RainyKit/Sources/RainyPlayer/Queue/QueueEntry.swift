import Foundation
import RainyModel

/// One place in the queue. Entries of the same track differ in `id`, and an entry keeps its `id` when its track's
/// details change.
public struct QueueEntry: Identifiable, Equatable, Codable, Sendable {
    // Indirect, so that copying a queue of thousands of entries copies one reference each instead of whole tracks.
    public indirect enum Content: Equatable, Codable, Sendable {
        case track(Track)
        case segment(TrackSegment, of: Track)
        case station(RadioStation)
    }

    public let id: UUID
    public internal(set) var content: Content
    /// Infinite mode added it.
    public internal(set) var isSuggestion = false

    public init(_ content: Content) {
        id = UUID()
        self.content = content
    }

    public init(_ track: Track) { self.init(.track(track)) }
    public init(_ segment: TrackSegment, of track: Track) { self.init(.segment(segment, of: track)) }
    public init(_ station: RadioStation) { self.init(.station(station)) }
}

extension QueueEntry {
    /// The track, also of a segment; nil for a station.
    public var track: Track? {
        switch content {
        case .track(let track), .segment(_, let track): track
        case .station: nil
        }
    }

    public var segment: TrackSegment? {
        if case .segment(let segment, _) = content { segment } else { nil }
    }

    public var isLive: Bool {
        if case .station = content { true } else { false }
    }

    /// An episode of a program, which has a bookmark. A song inside one is not an episode.
    public var isEpisode: Bool {
        if case .track(let track) = content { track.program } else { false }
    }

    /// A segment without a title of its own has its track's.
    public var title: String {
        switch content {
        case .track(let track): track.title
        case .segment(let segment, let track): segment.title.isEmpty ? track.title : segment.title
        case .station(let station): station.name
        }
    }

    public var artist: String {
        switch content {
        case .track(let track): track.artist
        case .segment(let segment, let track): segment.artist.isEmpty ? track.artist : segment.artist
        case .station: ""
        }
    }

    public var album: String { track?.album ?? "" }
    public var coverArt: String { track?.coverArt ?? "" }
}

// MARK: - Times

extension QueueEntry {
    /// Seconds; nil for a station and when the server does not know it.
    public var duration: TimeInterval? {
        let duration = switch content {
        case .track(let track): track.duration
        case .segment(let segment, _): segment.end - segment.start
        case .station: 0.0
        }
        return duration > 0 ? duration : nil
    }

    public func fileTime(_ entryTime: TimeInterval) -> TimeInterval {
        (segment?.start ?? 0) + entryTime
    }

    public func entryTime(_ fileTime: TimeInterval) -> TimeInterval {
        max(0, min(fileTime - (segment?.start ?? 0), duration ?? .infinity))
    }

    /// The nearest position playback can start from. The last second is left out: a stream that starts at the very end
    /// has no data, which looks like a failure.
    func playable(_ position: TimeInterval) -> TimeInterval {
        max(0, min(position, (duration ?? .infinity) - 1))
    }

    /// A stored position. One at the end, or that is none, starts over.
    func restored(_ position: TimeInterval) -> TimeInterval {
        position > 0 && position < (duration ?? .infinity) - 1 ? position : 0
    }
}
