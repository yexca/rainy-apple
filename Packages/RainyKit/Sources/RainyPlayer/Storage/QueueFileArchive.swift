import Foundation
import Synchronization

/// Two files in a directory: the queue, and the small one with the place in it that changes far more often.
public final class QueueFileArchive: QueueArchive {
    private struct Pending {
        var queue: ArchivedQueue?
        var place: ArchivedPlace?
        var writer: Task<Void, Never>?
    }

    private let directory: URL
    private let delay: Duration
    private let pending = Mutex(Pending())

    /// `delay` is how long the first of several changes waits for the others.
    public init(directory: URL, delay: Duration = .milliseconds(500)) {
        self.directory = directory
        self.delay = delay
    }

    @concurrent
    public func load() async -> ArchivedQueue? {
        guard var queue = read(ArchivedQueue.self, from: queueFile) else { return nil }
        queue.place = read(ArchivedPlace.self, from: placeFile)
        return queue
    }

    public func save(_ queue: ArchivedQueue) { change { $0.queue = queue } }
    public func save(_ place: ArchivedPlace) { change { $0.place = place } }

    public func flush() async {
        let writer = pending.withLock { $0.writer }
        // Only ends the delay: the writer goes on until nothing is left.
        writer?.cancel()
        await writer?.value
    }

    public func clear() async {
        pending.withLock {
            $0.queue = nil
            $0.place = nil
        }
        await flush()
        try? FileManager.default.removeItem(at: queueFile)
        try? FileManager.default.removeItem(at: placeFile)
    }

    private func change(_ change: (inout Pending) -> Void) {
        pending.withLock {
            change(&$0)
            guard $0.writer == nil else { return }
            $0.writer = Task.detached(priority: .utility) { [self] in
                try? await Task.sleep(for: delay)
                while writeNext() {}
            }
        }
    }

    /// Returns false when nothing was left to write.
    private func writeNext() -> Bool {
        let (queue, place) = pending.withLock { pending in
            defer {
                if pending.queue == nil, pending.place == nil { pending.writer = nil }
                pending.queue = nil
                pending.place = nil
            }
            return (pending.queue, pending.place)
        }
        if let queue { write(queue, to: queueFile) }
        if let place { write(place, to: placeFile) }
        return queue != nil || place != nil
    }

    private var queueFile: URL { directory.appending(path: "queue.json") }
    private var placeFile: URL { directory.appending(path: "place.json") }

    private func read<Value: Decodable>(_ type: Value.Type, from file: URL) -> Value? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Playback goes on when the disk is full; the next change tries again.
    private func write(_ value: some Encodable, to file: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(value).write(to: file, options: .atomic)
    }
}
