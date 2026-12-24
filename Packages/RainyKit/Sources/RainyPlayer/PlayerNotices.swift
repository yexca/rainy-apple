import Foundation

/// What the player has to tell the listener. A notice stays until it is dismissed or no longer true.
public struct PlayerNotices: Equatable, Sendable {
    public enum Kind: Sendable { case leftOut, failure, stop, serverQueue }

    /// Songs that were not queued; `PlayerStore.putBackLeftOutSongs()` undoes it.
    public internal(set) var leftOut: LeftOutSongs?
    public internal(set) var failure: PlaybackFailure?
    /// The timer that stopped playback.
    public internal(set) var stop: StopTimer.Part?
    /// Another app changed the server's queue; `PlayerStore.takeServerQueue()` changes to it.
    public internal(set) var serverQueue: ServerQueueOffer?
}

public struct PlaybackFailure: Identifiable, Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        /// The entry could not be played, and the next one plays.
        case skipped(QueueEntry)
        /// The entry could not be played, and playback paused: there is no next one, or several failed in a row.
        case paused(QueueEntry)
        /// There is no connection and the entry is not on this device, so another one plays. Entries that were passed
        /// over with it are not told apart.
        case needsConnection(QueueEntry)
        /// The session is over. Playback paused.
        case signedOut
    }

    public let id = UUID()
    public let outcome: Outcome

    public static func == (one: Self, other: Self) -> Bool { one.id == other.id }
}

public struct ServerQueueOffer: Equatable, Sendable {
    /// Client name of the app that changed it.
    public let changedBy: String
    public let updatedAt: Date?
    public let count: Int
    public let current: QueueEntry
}
