import Foundation
import RainyModel

/// Which songs stay out when a list is queued.
struct SkipRules {
    /// Seconds; nil lets long songs in.
    var longSong: TimeInterval?
    var instrumentals: Bool

    init(_ settings: PlayerSettings) {
        longSong = settings.skipsLongTracks ? Double(settings.longTrackMinutes) * 60 : nil
        instrumentals = settings.skipsInstrumentals
    }

    func isLong(_ entry: QueueEntry) -> Bool {
        guard let longSong, !entry.isEpisode, let duration = entry.duration else { return false }
        return duration >= longSong
    }

    func isInstrumental(_ entry: QueueEntry) -> Bool {
        guard instrumentals else { return false }
        return switch entry.content {
        case .track(let track): !track.program && InstrumentalTitle.matches(track.title)
        case .segment(let segment, _): InstrumentalTitle.matches(segment.title)
        case .station: false
        }
    }

    /// The song at `picked` always stays. A rule that it matches, or that would leave nothing, is not applied.
    func apply(to entries: [QueueEntry], picked: Int?) -> (entries: [QueueEntry], picked: Int?, leftOut: LeftOutList?) {
        var kept = Array(entries.indices)
        func leaveOut(_ matches: (QueueEntry) -> Bool) -> Int {
            if let picked, matches(entries[picked]) { return 0 }
            let rest = kept.filter { !matches(entries[$0]) }
            guard !rest.isEmpty else { return 0 }
            defer { kept = rest }
            return kept.count - rest.count
        }
        let long = leaveOut(isLong)
        let instrumental = leaveOut(isInstrumental)
        guard long + instrumental > 0 else { return (entries, picked, nil) }

        let list = kept.map { entries[$0] }
        let keptIDs = Set(list.map(\.id))
        let leftOut = LeftOutList(
            notice: LeftOutSongs(id: UUID(), long: long, instrumental: instrumental),
            all: entries.map(\.id),
            songs: entries.filter { !keptIDs.contains($0.id) }
        )
        return (list, picked.flatMap(kept.firstIndex), leftOut)
    }
}

/// How many songs of a list the skip settings left out.
public struct LeftOutSongs: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let long: Int
    public let instrumental: Int
}

/// What it takes to put them back.
struct LeftOutList {
    let notice: LeftOutSongs
    /// The whole list as it was queued.
    let all: [QueueEntry.ID]
    let songs: [QueueEntry]

    /// Each song goes after the one it followed in the list, but none before `current`, where it would never play:
    /// those go right after it. The order stays as it is when nothing of the list is left in it.
    func putBack(into order: [QueueEntry.ID], current: QueueEntry.ID?) -> [QueueEntry.ID] {
        let present = Set(order)
        let missing = Set(songs.lazy.map(\.id)).subtracting(present)

        var leading: [QueueEntry.ID] = []
        var following: [QueueEntry.ID: [QueueEntry.ID]] = [:]
        var anchor: QueueEntry.ID?
        for id in all {
            if present.contains(id) {
                anchor = id
            } else if missing.contains(id) {
                if let anchor { following[anchor, default: []].append(id) } else { leading.append(id) }
            }
        }
        guard anchor != nil else { return order }
        let first = all.first { present.contains($0) }

        var result: [QueueEntry.ID] = []
        var behind: [QueueEntry.ID] = []
        var isBeforeCurrent = current.map(present.contains) ?? false
        for id in order {
            if id == first {
                if isBeforeCurrent { behind += leading } else { result += leading }
            }
            result.append(id)
            if id == current {
                isBeforeCurrent = false
                result += behind
            }
            if isBeforeCurrent { behind += following[id] ?? [] } else { result += following[id] ?? [] }
        }
        return result
    }
}
