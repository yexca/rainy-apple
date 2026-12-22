import Foundation

/// Keeps the queue on this device, for one account.
public protocol QueueArchive: Sendable {
    /// Nil when there is none or it cannot be read.
    func load() async -> ArchivedQueue?
    /// Both return at once and write later. Of several changes in a row only the last one has to be written.
    func save(_ queue: ArchivedQueue)
    func save(_ place: ArchivedPlace)
    /// Returns when everything is written.
    func flush() async
    /// Removes everything, also what was not written yet.
    func clear() async
}

/// Changes when the listener edits the queue, and can be large.
public struct ArchivedQueue: Equatable, Codable, Sendable {
    public var entries: [QueueEntry]
    /// The unshuffled order while shuffled.
    public var originalOrder: [QueueEntry.ID]?
    /// Not written with the queue: `load()` puts it in.
    public var place: ArchivedPlace?

    private enum CodingKeys: CodingKey { case entries, originalOrder }

    init(entries: [QueueEntry], originalOrder: [QueueEntry.ID]?, place: ArchivedPlace? = nil) {
        self.entries = entries
        self.originalOrder = originalOrder
        self.place = place
    }
}

/// Changes all the time while music plays, and is small.
public struct ArchivedPlace: Equatable, Codable, Sendable {
    public var entry: QueueEntry.ID
    /// Entry time.
    public var position: TimeInterval
    /// What the server may have from this device.
    public var serverMarks: [QueueMark]
}

extension RestoredQueue {
    /// Nil for an empty queue.
    init?(_ archived: ArchivedQueue) {
        guard !archived.entries.isEmpty else { return nil }
        entries = archived.entries
        currentIndex = 0
        position = 0
        if let place = archived.place, let index = entries.firstIndex(where: { $0.id == place.entry }) {
            currentIndex = index
            position = entries[index].restored(place.position)
        }
        if let order = archived.originalOrder, order.count == entries.count, Set(order) == Set(entries.map(\.id)) {
            originalOrder = order
        }
    }
}
