import Foundation
import RainyModel

/// How far the listener is in an episode of a program. The player removes the bookmark of an episode that is finished.
public enum EpisodeProgress: Equatable, Sendable {
    case new
    /// `fraction` is 0...1. It and `remaining`, in seconds, are 0 when the length is unknown.
    case started(fraction: Double, remaining: TimeInterval)
    case played

    /// `bookmark` is in seconds.
    public init(of episode: Track, bookmark: TimeInterval?) {
        guard let bookmark else {
            self = episode.playCount > 0 ? .played : .new
            return
        }
        guard episode.duration > 0 else {
            self = .started(fraction: 0, remaining: 0)
            return
        }
        let position = bookmark.clamped(to: 0...episode.duration)
        self = .started(fraction: position / episode.duration, remaining: episode.duration - position)
    }

    /// Where a show goes on: at the first episode that is not played, or at the first one when all are. Nil for a show
    /// without episodes.
    public static func indexToContinue(_ episodes: [Track], bookmarks: [Track.ID: TimeInterval]) -> Int? {
        let next = episodes.firstIndex { EpisodeProgress(of: $0, bookmark: bookmarks[$0.id]) != .played }
        return next ?? episodes.indices.first
    }
}
