import Foundation
import RainyModel
@testable import RainyPlayer

func track(_ id: String, duration: TimeInterval = 180, _ change: (inout Track) -> Void = { _ in }) -> Track {
    var track = Track(id: EntityID(id))
    track.title = id
    track.artist = "Artist of \(id)"
    track.duration = duration
    track.suffix = "mp3"
    track.codec = "mp3"
    track.bitrate = 256
    change(&track)
    return track
}

func episode(_ id: String, duration: TimeInterval = 3600) -> Track {
    track(id, duration: duration) { $0.program = true }
}

func songs(_ ids: String...) -> [QueueEntry] { ids.map { QueueEntry(track($0)) } }

func station(_ id: String = "station") -> QueueEntry {
    QueueEntry(RadioStation(id: EntityID(id), name: id, streamUrl: "https://radio.example/\(id)"))
}

func suggestion(_ id: String) -> QueueEntry {
    var entry = QueueEntry(track(id))
    entry.isSuggestion = true
    return entry
}

/// A song from 10:00 to 14:00 inside an hour-long file.
func song(inside file: Track = track("file", duration: 3600), position: Int = 2) -> QueueEntry {
    QueueEntry(TrackSegment(position: position, startMs: 600_000, endMs: 840_000, title: "Song"), of: file)
}

/// A queue as the server sends it.
func serverQueue(
    _ tracks: [Track], current: Int? = 0, position: TimeInterval = 0, segments: [Int]? = nil
) -> ServerQueue {
    var queue = ServerQueue()
    queue.trackIds = tracks.map(\.id)
    queue.segments = segments ?? tracks.map { _ in 0 }
    queue.currentId = current.map { tracks[$0].id }
    queue.currentIndex = current ?? -1
    queue.positionMs = Int64(position * 1000)
    queue.tracks = tracks
    return queue
}

extension QueueEntry {
    /// The id of the track or the station.
    var name: String {
        if case .station(let station) = content { station.id.rawValue } else { track?.id.rawValue ?? "" }
    }
}

extension Sequence<QueueEntry> {
    var names: [String] { map(\.name) }
}

extension Sequence<PlayerEffect> {
    var loads: [LoadRequest] { compactMap { if case .load(let request) = $0 { request } else { nil } } }
    var preloads: [LoadRequest] { compactMap { if case .preload(let request) = $0 { request } else { nil } } }
    var questions: [Int] { compactMap { if case .checkServer(let question) = $0 { question } else { nil } } }
    var shown: [NowPlayingInfo?] { compactMap { if case .show(let info) = $0 { .some(info) } else { nil } } }
    var plays: [Track.ID] { compactMap { if case .submitPlay(let track, _) = $0 { track } else { nil } } }
    var savedQueues: [ServerQueueUpdate] {
        compactMap { if case .saveServerQueue(let queue) = $0 { queue } else { nil } }
    }
    var savedBookmarks: [TimeInterval?] {
        compactMap { if case .saveBookmark(let position, _) = $0 { .some(position) } else { nil } }
    }
    var searches: [SongSearch.Request] {
        compactMap { if case .findSongs(let request) = $0 { request } else { nil } }
    }
    var places: [ArchivedPlace] { compactMap { if case .archivePlace(let place) = $0 { place } else { nil } } }
    var volumes: [(Float, TimeInterval)] {
        compactMap { if case .setVolume(let volume, let duration) = $0 { (volume, duration) } else { nil } }
    }
}
