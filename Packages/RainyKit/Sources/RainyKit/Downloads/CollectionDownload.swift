import Observation
import RainyModel
import RainyStore

/// An album, a list, the favorites, or a single song that the listener wants on this device.
@MainActor @Observable
public final class CollectionDownload: Identifiable {
    public enum State: Sendable {
        /// Something is missing that the app is going to download.
        case running
        /// The listener stopped it. What is there stays.
        case stopped
        /// Everything is there that can be. `failures` tells what cannot.
        case finished
    }

    public nonisolated let target: DownloadTarget
    /// The details of an album or a show, and of a playlist.
    public private(set) var album: Album?
    public private(set) var playlist: Playlist?
    /// In the order of the collection. The same song can be there twice.
    public private(set) var songs: [Track.ID] = []
    /// The server does not have the album or the playlist any more, or not for this account.
    public private(set) var isGone = false

    /// Different songs, without those that the listener removed.
    public private(set) var songCount = 0
    public private(set) var finishedCount = 0
    /// How many songs cannot be had, and why.
    public private(set) var failures: [DownloadFailure: Int] = [:]
    private var isStopped = false
    private var isChecked = false

    @ObservationIgnored var record: SavedCollection {
        didSet { publish() }
    }

    init(_ record: SavedCollection) {
        target = DownloadTarget(record.collection)
        self.record = record
        publish()
    }

    public nonisolated var id: DownloadTarget { target }

    public var state: State {
        if isStopped { return .stopped }
        return isChecked && finishedCount + failures.values.reduce(0, +) >= songCount ? .finished : .running
    }

    var coverArt: String? {
        let id = record.album?.coverArt ?? record.playlist?.coverArt
        return id?.isEmpty == false ? id : nil
    }

    private func publish() {
        if album != record.album { album = record.album }
        if playlist != record.playlist { playlist = record.playlist }
        if songs != record.members { songs = record.members }
        if isGone != record.isGone { isGone = record.isGone }
        if isStopped != record.isStopped { isStopped = record.isStopped }
        if isChecked != (record.checkedAt != nil) { isChecked = record.checkedAt != nil }
    }

    /// Counts a song that has another state now; nil when it is not in here. Only what differs is touched, because
    /// everybody who shows it is told.
    func recount(from old: SongDownload.State?, to new: SongDownload.State?) {
        func isCounted(_ state: SongDownload.State?) -> Int { state == nil || state == .failed(.removed) ? 0 : 1 }
        func isFinished(_ state: SongDownload.State?) -> Int { state == .finished ? 1 : 0 }
        if isCounted(old) != isCounted(new) { songCount += isCounted(new) - isCounted(old) }
        if isFinished(old) != isFinished(new) { finishedCount += isFinished(new) - isFinished(old) }
        if case .failed(let failure) = old, failure != .removed {
            let count = failures[failure, default: 0] - 1
            failures[failure] = count == 0 ? nil : count
        }
        if case .failed(let failure) = new, failure != .removed { failures[failure, default: 0] += 1 }
    }
}
