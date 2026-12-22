import Foundation
import RainyModel

/// One play of an entry, for the listening history.
struct PlayReport {
    /// Nil until the first sound.
    var startedAt: Date?
    var isSubmitted = false
    /// Seconds of sound, as the player counts them, when the play began.
    let heardBefore: TimeInterval

    /// How much of a track has to be heard.
    static func threshold(for track: Track) -> TimeInterval {
        track.duration > 0 ? min(track.duration / 2, 240) : 240
    }
}

extension QueueEntry {
    /// The track whose plays are reported. A song inside a file is no track of the server, and neither is a station.
    var reportedTrack: Track? {
        if case .track(let track) = content { track } else { nil }
    }
}
