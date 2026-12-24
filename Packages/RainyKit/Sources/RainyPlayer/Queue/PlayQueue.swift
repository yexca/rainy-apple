import Foundation
import RainyModel

/// The entries in the order they play, and which one is current. There is a current entry unless the queue is empty.
struct PlayQueue {
    private(set) var entries: [QueueEntry] = []
    private(set) var currentIndex: Int?
    /// While shuffled, the ids of the same entries in the order before.
    private(set) var originalOrder: [QueueEntry.ID]?
    /// Changes with `entries`, so that nobody has to compare thousands of them.
    private(set) var revision = 0

    var isShuffled: Bool { originalOrder != nil }
    var current: QueueEntry? { currentIndex.map { entries[$0] } }
    var upcoming: ArraySlice<QueueEntry> { entries.dropFirst((currentIndex ?? -1) + 1) }

    /// The entry after the current one. The current one follows itself when it is alone and `wraps`.
    func next(wraps: Bool) -> QueueEntry? { indexOfNext(wraps: wraps).map { entries[$0] } }

    /// The first entry after the current one that `fits`. With `wraps` the current one comes last.
    func indexOfNext(wraps: Bool, where fits: (QueueEntry) -> Bool = { _ in true }) -> Int? {
        guard let index = currentIndex else { return nil }
        return entries[(index + 1)...].firstIndex(where: fits)
            ?? (wraps ? entries[...index].firstIndex(where: fits) : nil)
    }

    /// The same in the other direction.
    func indexOfPrevious(wraps: Bool, where fits: (QueueEntry) -> Bool = { _ in true }) -> Int? {
        guard let index = currentIndex else { return nil }
        return entries[..<index].lastIndex(where: fits)
            ?? (wraps ? entries[index...].lastIndex(where: fits) : nil)
    }
}

// MARK: - The current entry

extension PlayQueue {
    /// Returns false at the end.
    mutating func moveToNext(wraps: Bool) -> Bool {
        guard let index = indexOfNext(wraps: wraps) else { return false }
        currentIndex = index
        return true
    }

    /// Returns false at the start.
    mutating func moveToPrevious(wraps: Bool) -> Bool {
        guard let index = indexOfPrevious(wraps: wraps) else { return false }
        currentIndex = index
        return true
    }

    mutating func moveTo(index: Int) { currentIndex = index }

    /// Returns false when the entry is not in the queue.
    mutating func moveTo(_ id: QueueEntry.ID) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        currentIndex = index
        return true
    }
}

// MARK: - Edits

extension PlayQueue {
    mutating func replace(
        with new: [QueueEntry],
        startingAt start: Int? = nil,
        shuffled: Bool = false,
        using random: inout some RandomNumberGenerator
    ) {
        entries = new
        currentIndex = new.isEmpty ? nil : start ?? (shuffled ? Int.random(in: new.indices, using: &random) : 0)
        originalOrder = nil
        revision += 1
        if shuffled { shuffle(using: &random) }
    }

    mutating func restore(_ saved: RestoredQueue) {
        entries = saved.entries
        currentIndex = saved.entries.isEmpty ? nil : saved.currentIndex
        originalOrder = saved.originalOrder
        revision += 1
    }

    /// Empties the queue. Shuffle stays on for the next one.
    mutating func clear() {
        entries = []
        currentIndex = nil
        if isShuffled { originalOrder = [] }
        revision += 1
    }

    mutating func insertNext(_ new: [QueueEntry]) {
        guard let current, let index = currentIndex else { return }
        insert(new, at: index + 1) { order in order.firstIndex(of: current.id).map { $0 + 1 } }
    }

    /// Adds what the listener chose before the suggestions that have not played yet.
    mutating func append(_ new: [QueueEntry]) {
        let index = upcoming.firstIndex { $0.isSuggestion }
        let suggestion = index.map { entries[$0].id }
        insert(new, at: index ?? entries.count) { order in suggestion.flatMap(order.firstIndex) }
    }

    mutating func appendSuggestions(_ new: [QueueEntry]) {
        insert(new, at: entries.count) { _ in nil }
    }

    /// `original` finds the place in the unshuffled order; nil is its end.
    private mutating func insert(_ new: [QueueEntry], at index: Int, original: ([QueueEntry.ID]) -> Int?) {
        entries.insert(contentsOf: new, at: index)
        if let order = originalOrder {
            originalOrder?.insert(contentsOf: new.map(\.id), at: original(order) ?? order.count)
        }
        revision += 1
    }

    /// When the current entry is among them, the one that took its place becomes current, or the new last one.
    mutating func remove(_ ids: Set<QueueEntry.ID>) {
        guard let index = currentIndex else { return }
        let kept = entries.filter { !ids.contains($0.id) }
        guard kept.count < entries.count else { return }
        let before = entries[..<index].count { !ids.contains($0.id) }
        entries = kept
        currentIndex = kept.isEmpty ? nil : min(before, kept.count - 1)
        originalOrder?.removeAll { ids.contains($0) }
        revision += 1
    }

    mutating func removeUpcoming(where condition: (QueueEntry) -> Bool = { _ in true }) {
        remove(Set(upcoming.lazy.filter(condition).map(\.id)))
    }

    /// Puts entries, in the order they have, before another one or at the end. The unshuffled order stays as it is.
    mutating func move(_ ids: Set<QueueEntry.ID>, before target: QueueEntry.ID?) {
        let current = current?.id
        // A target that moves itself stands for the entry after it.
        let place = target.flatMap { target in
            entries.drop { $0.id != target }.first { !ids.contains($0.id) }?.id
        }
        let moving = entries.filter { ids.contains($0.id) }
        guard !moving.isEmpty else { return }
        entries.removeAll { ids.contains($0.id) }
        entries.insert(contentsOf: moving, at: entries.firstIndex { $0.id == place } ?? entries.count)
        currentIndex = entries.firstIndex { $0.id == current }
        revision += 1
    }

    /// Replaces the details of tracks, wherever they are queued.
    mutating func update(_ tracks: [Track.ID: Track]) {
        var changed = false
        for index in entries.indices {
            guard let old = entries[index].track, let new = tracks[old.id], new != old else { continue }
            entries[index].content = entries[index].segment.map { .segment($0, of: new) } ?? .track(new)
            changed = true
        }
        if changed { revision += 1 }
    }

    /// Puts songs that a skip rule left out next to the ones they followed.
    mutating func putBack(_ leftOut: LeftOutList) {
        let order = leftOut.putBack(into: entries.map(\.id), current: current?.id)
        guard order.count > entries.count else { return }
        originalOrder = originalOrder.map { leftOut.putBack(into: $0, current: current?.id) }
        let current = current?.id
        arrange(entries + leftOut.songs, by: order)
        currentIndex = entries.firstIndex { $0.id == current }
    }

    private mutating func arrange(_ all: [QueueEntry], by order: [QueueEntry.ID]) {
        let byID = Dictionary(all.map { ($0.id, $0) }) { first, _ in first }
        entries = order.compactMap { byID[$0] }
        revision += 1
    }
}

// MARK: - Shuffle

extension PlayQueue {
    mutating func shuffle(using random: inout some RandomNumberGenerator) {
        guard !isShuffled else { return }
        originalOrder = entries.map(\.id)
        guard let index = currentIndex else { return }
        entries.swapAt(0, index)
        entries[1...].shuffle(using: &random)
        currentIndex = 0
        revision += 1
    }

    mutating func unshuffle() {
        guard let order = originalOrder else { return }
        originalOrder = nil
        guard let current = current?.id else { return }
        arrange(entries, by: order)
        currentIndex = entries.firstIndex { $0.id == current }
    }
}
