import Foundation
import RainyModel

/// Infinite mode: when to ask the server for more songs, and with what.
struct SongSearch {
    struct Request: Equatable {
        let number: Int
        /// The newest last.
        let seeds: [Track.ID]
        let excluding: [Track.ID]
        static let size = 10
    }

    /// The number of the request on its way.
    private(set) var running: Int?
    private var requests = 0
    /// What the last request was about. It is not repeated for the same queue.
    private var last: Subject?

    private struct Subject: Equatable {
        let current: QueueEntry.ID
        let count: Int
        let seeds: [Track.ID]
    }

    mutating func next(for queue: PlayQueue) -> Request? {
        guard running == nil, let current = queue.current, !current.isLive, !current.isEpisode,
              queue.upcoming.count <= 2 else { return nil }
        let subject = Subject(current: current.id, count: queue.entries.count, seeds: Self.seeds(of: queue))
        guard subject != last else { return nil }
        last = subject
        requests += 1
        running = requests
        return Request(number: requests, seeds: subject.seeds, excluding: Self.excluded(by: queue))
    }

    /// Returns false for an answer that nobody waits for any more.
    mutating func finish(_ number: Int) -> Bool {
        guard number == running else { return false }
        running = nil
        return true
    }

    /// Forgets the request on its way. Returns whether there was one.
    mutating func reset() -> Bool {
        defer {
            running = nil
            last = nil
        }
        return running != nil
    }

    static func seeds(of queue: PlayQueue) -> [Track.ID] {
        let played = queue.entries.dropLast(queue.upcoming.count)
        let chosen = queue.upcoming.filter { !$0.isSuggestion }
        let recent = [chosen.reversed(), played.reversed()].lazy.joined().lazy
            .filter { !$0.isEpisode }
            .compactMap { $0.track?.id }
        return Array(unique(recent, limit: 5).reversed())
    }

    static func excluded(by queue: PlayQueue) -> [Track.ID] {
        unique(queue.entries.reversed().lazy.compactMap { $0.track?.id }, limit: 500)
    }

    private static func unique(_ ids: some Sequence<Track.ID>, limit: Int) -> [Track.ID] {
        var seen: Set<Track.ID> = []
        var result: [Track.ID] = []
        for id in ids where seen.insert(id).inserted {
            result.append(id)
            if result.count == limit { break }
        }
        return result
    }
}

extension PlayQueue {
    /// The songs infinite mode found, without those that are queued already or that a skip rule leaves out.
    func suggestions(from tracks: [Track], rules: SkipRules) -> [QueueEntry] {
        var seen = Set(entries.lazy.compactMap { $0.track?.id })
        return tracks.compactMap { track in
            var entry = QueueEntry(track)
            entry.isSuggestion = true
            guard !rules.isLong(entry), !rules.isInstrumental(entry), seen.insert(track.id).inserted else { return nil }
            return entry
        }
    }
}
