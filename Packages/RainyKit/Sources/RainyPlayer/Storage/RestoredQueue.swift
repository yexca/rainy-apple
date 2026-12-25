import Foundation
import RainyModel

/// A queue as it was left, on this device or on the server.
struct RestoredQueue {
    var entries: [QueueEntry]
    var currentIndex: Int
    /// The unshuffled order when it was shuffled.
    var originalOrder: [QueueEntry.ID]?
    /// Entry time.
    var position: TimeInterval
}

extension RestoredQueue {
    /// `segments` are those of every track that a segment is queued of. Nil for an empty queue.
    /// - Parameter isHere: Whether this device has the file of a song that the server lost.
    init?(
        _ server: ServerQueue, segments: [Track.ID: [TrackSegment]], isHere: (Track.ID) -> Bool = { _ in false }
    ) {
        let tracks = Dictionary(server.tracks.map { ($0.id, $0) }) { first, _ in first }
        let savedIndex = server.savedIndex
        entries = []
        var current: Int?
        for (index, id) in server.trackIds.enumerated() {
            guard let track = tracks[id], !track.missing || isHere(id) else { continue }
            let position = index < server.segments.count ? server.segments[index] : 0
            let entry: QueueEntry
            if position > 0 {
                guard let segment = segments[id]?.first(where: { $0.position == position }) else { continue }
                entry = QueueEntry(segment, of: track)
            } else {
                entry = QueueEntry(track)
            }
            if index == savedIndex { current = entries.count }
            entries.append(entry)
        }
        guard !entries.isEmpty else { return nil }
        currentIndex = current ?? 0
        position = 0
        if let current { position = entries[current].restored(serverPosition: Double(server.positionMs) / 1000) }
    }
}

extension ServerQueue {
    /// Where the current track is in `trackIds`.
    var savedIndex: Int? {
        guard let currentId else { return nil }
        if trackIds.indices.contains(currentIndex), trackIds[currentIndex] == currentId { return currentIndex }
        return trackIds.firstIndex(of: currentId)
    }
}

extension QueueEntry {
    /// The server keeps a file time. Outside the entry's segment it means nothing.
    func restored(serverPosition: TimeInterval) -> TimeInterval {
        guard let segment else { return restored(serverPosition) }
        return serverPosition < segment.end ? restored(serverPosition - segment.start) : 0
    }
}

extension ServerQueueUpdate {
    /// Nil when the server cannot keep the queue: while a station plays, and beyond its limit.
    init?(_ queue: PlayQueue, position: TimeInterval) {
        guard queue.current?.isLive != true else { return nil }
        var tracks: [Track.ID] = []
        var segments: [Int] = []
        var currentIndex: Int?
        for (index, entry) in queue.entries.enumerated() {
            guard let track = entry.track else { continue }
            if index == queue.currentIndex { currentIndex = tracks.count }
            tracks.append(track.id)
            segments.append(entry.segment?.position ?? 0)
        }
        guard tracks.count <= 10_000 else { return nil }
        self.init(
            trackIds: tracks,
            segments: segments,
            currentId: queue.current?.track?.id,
            currentIndex: currentIndex,
            positionMs: Int64(((queue.current?.fileTime(position) ?? 0) * 1000).rounded())
        )
    }
}
