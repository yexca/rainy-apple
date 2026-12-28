import Foundation
import RainyPlayer

/// What the listener wants to make a picture of.
public struct SongToShare: Identifiable, Sendable {
    public let id = UUID()
    /// A song inside a file has a title and lyrics of its own.
    public let entry: QueueEntry
    /// The part of the lyrics to start with; nil for the song itself.
    public let line: LyricSheet.Line.ID?

    public init(_ entry: QueueEntry, line: LyricSheet.Line.ID? = nil) {
        (self.entry, self.line) = (entry, line)
    }
}
