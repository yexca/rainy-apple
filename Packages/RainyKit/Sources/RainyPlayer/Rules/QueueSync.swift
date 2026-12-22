import Foundation
import RainyModel

/// Decides when the server gets the queue.
struct QueueSync {
    /// Nothing is sent before the start has looked at the server's queue.
    var isEnabled = false
    /// Uptime of the next save.
    private(set) var dueAt: TimeInterval?
    /// Seconds of sound, as the player counts them, when a save was due last.
    private(set) var savedAt: TimeInterval = 0
    /// Marks of the queues of this device that the server may have: the last one it confirmed, and one it did not.
    var marks: [QueueMark] = []

    private var hasChanged = false
    private var hasSought = false
    private var running: (queue: ServerQueueUpdate, sought: Bool)?
    /// A save came due while another one was on its way.
    private var isWaiting = false
    private var confirmed: ServerQueueUpdate?

    static let interval: TimeInterval = 30

    /// The player got `queue` from the server or from this device. It is not sent back before it changes.
    mutating func adopt(_ queue: ServerQueueUpdate?) {
        confirmed = queue
        hasChanged = false
        hasSought = false
        dueAt = nil
    }

    mutating func change(at now: TimeInterval, sought: Bool = false) {
        hasChanged = true
        if sought { hasSought = true }
        dueAt = now + 10
    }

    /// Playback goes on: what is stored gets old.
    mutating func progress(heard: TimeInterval, at now: TimeInterval) {
        guard isEnabled, dueAt == nil, (savedAt + Self.interval).isDue(at: heard) else { return }
        hasChanged = true
        dueAt = now
    }

    mutating func flush(at now: TimeInterval) {
        if hasChanged { dueAt = now }
    }

    /// What to send now. `queue` is nil while there is nothing the server could keep.
    mutating func next(
        _ queue: () -> ServerQueueUpdate?, heard: TimeInterval, at now: TimeInterval
    ) -> ServerQueueUpdate? {
        guard isEnabled, let dueAt, dueAt.isDue(at: now) else { return nil }
        self.dueAt = nil
        savedAt = heard
        guard running == nil else {
            isWaiting = true
            return nil
        }
        return save(queue())
    }

    /// Returns what to send next.
    mutating func finish(success: Bool, next queue: () -> ServerQueueUpdate?) -> ServerQueueUpdate? {
        guard let request = running else { return nil }
        running = nil
        if success {
            confirmed = request.queue
            marks = [QueueMark(request.queue)]
        } else {
            // The server may have it all the same, so nothing counts as confirmed.
            confirmed = nil
            hasChanged = true
            hasSought = hasSought || request.sought
        }
        guard isWaiting else { return nil }
        isWaiting = false
        return save(queue())
    }

    /// What to send before the end, also while another save is on its way.
    mutating func last(_ queue: () -> ServerQueueUpdate?) -> ServerQueueUpdate? {
        guard isEnabled else { return nil }
        if running != nil { confirmed = nil }
        return save(queue())
    }

    private mutating func save(_ queue: ServerQueueUpdate?) -> ServerQueueUpdate? {
        guard hasChanged, let queue else { return nil }
        let sought = hasSought
        hasChanged = false
        hasSought = false
        if let confirmed, confirmed.isLike(queue), !sought || confirmed.positionMs == queue.positionMs { return nil }
        running = (queue, sought)
        marks = Array(marks.prefix(1)) + [QueueMark(queue)]
        return queue
    }
}

extension ServerQueueUpdate {
    /// Positions in the same step of 5 seconds are not worth a request.
    func isLike(_ other: Self) -> Bool {
        func step(_ milliseconds: Int64) -> Int64 { (milliseconds + 2500) / 5000 }
        return step(positionMs) == step(other.positionMs) && currentIndex == other.currentIndex
            && trackIds == other.trackIds && segments == other.segments
    }
}

/// Tells one queue from another without keeping both: a hash that is the same after a restart.
public struct QueueMark: Hashable, Codable, Sendable {
    private let hash: UInt64

    init(_ queue: ServerQueueUpdate) {
        self.init(queue.trackIds, segments: queue.segments, index: queue.currentIndex, positionMs: queue.positionMs)
    }

    init(_ queue: ServerQueue) {
        self.init(queue.trackIds, segments: queue.segments, index: queue.savedIndex, positionMs: queue.positionMs)
    }

    private init(_ tracks: [Track.ID], segments: [Int], index: Int?, positionMs: Int64) {
        // FNV-1a.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func add(_ byte: UInt8) { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        func add(_ number: Int64) { withUnsafeBytes(of: number.littleEndian) { $0.forEach(add) } }
        for (offset, track) in tracks.enumerated() {
            track.rawValue.utf8.forEach(add)
            add(Int64(offset < segments.count ? segments[offset] : 0))
        }
        add(Int64(index ?? -1))
        add(positionMs)
        self.hash = hash
    }
}
