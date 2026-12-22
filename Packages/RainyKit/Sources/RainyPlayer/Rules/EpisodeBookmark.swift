import Foundation
import RainyModel

/// The bookmark of the program episode that is current.
struct EpisodeBookmark {
    private enum Stored {
        case unread
        /// Nil: there is none.
        case known(TimeInterval?)
    }

    let track: Track.ID
    private let duration: TimeInterval
    private var stored = Stored.unread
    private var hasPlayed = false
    private var isPlaced = false
    /// Seconds of sound, as the player counts them, when it was saved last.
    private(set) var savedAt: TimeInterval

    static let interval: TimeInterval = 15

    init?(_ entry: QueueEntry, heard: TimeInterval) {
        guard entry.isEpisode, let track = entry.track else { return nil }
        self.track = track.id
        duration = track.duration
        savedAt = heard
    }

    /// Whether to ask the server before loading. Once something played, or the listener chose a position, that counts.
    var needsReading: Bool {
        if case .unread = stored { !hasPlayed && !isPlaced } else { false }
    }

    /// Returns where to go on, nil to stay where the entry is.
    mutating func read(_ position: TimeInterval?) -> TimeInterval? {
        stored = .known(position)
        return position.flatMap(worthKeeping)
    }

    /// The listener chose a position.
    mutating func place() { isPlaced = true }
    mutating func play() { hasPlayed = true }

    /// Whether the bookmark has to be removed, now that the episode played to its end. Answers like `save`.
    func finish() -> TimeInterval?? {
        if case .known(nil) = stored { nil } else { .some(nil) }
    }

    /// What to store now; nil when there is nothing to do, `.some(nil)` to remove the bookmark.
    mutating func save(_ position: TimeInterval, heard: TimeInterval) -> TimeInterval?? {
        savedAt = heard
        let next = worthKeeping(position)
        switch stored {
        case .unread:
            // Its first seconds say nothing about a bookmark nobody could read.
            guard hasPlayed, next != nil || position > Self.start else { return nil }
        case .known(let old):
            if let old, let next, abs(old - next) < 1 { return nil }
            if old == nil, next == nil { return nil }
        }
        stored = .known(next)
        return .some(next)
    }

    /// The server did not take the last change.
    mutating func saveFailed() { stored = .unread }

    /// Nil in the first seconds and for an episode that is as good as finished.
    private func worthKeeping(_ position: TimeInterval) -> TimeInterval? {
        guard position.isFinite, position > Self.start else { return nil }
        return duration > 0 && position >= duration - 30 ? nil : position
    }

    private static let start: TimeInterval = 5
}
