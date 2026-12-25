import Observation
import RainyModel
import RainyStore

/// One song that is on this device, or on its way. A row that shows it is only drawn again when this song changes.
@MainActor @Observable
public final class SongDownload: Identifiable {
    public enum State: Equatable, Sendable {
        case waiting, running, finished
        case failed(DownloadFailure)
    }

    public nonisolated let id: Track.ID
    /// The details, to show and play the song without the server.
    public private(set) var track: Track
    public private(set) var state = State.waiting
    /// How much of the file is there, 0...1.
    public internal(set) var progress = 0.0
    /// The song is on this device, and the server does not have it any more.
    public private(set) var isGone = false
    /// The server could not send it again: it does not have the song any more, or misses the file.
    public private(set) var isOnlyCopy = false
    /// It waits, but the listener stopped everything that has it.
    public internal(set) var isStopped = false

    @ObservationIgnored var record: Download
    /// The transfer, while it runs.
    @ObservationIgnored var transfer: Task<Void, Never>?
    /// Tries in a row that broke off or that the server could not serve.
    @ObservationIgnored var strikes = 0

    init(_ record: Download) {
        id = record.track.id
        track = record.track
        self.record = record
        publish()
    }

    var failure: DownloadFailure? {
        get { record.failure.map { DownloadFailure(rawValue: $0) ?? .refused } }
        set { record.failure = newValue?.rawValue }
    }

    /// How much of it is in the size of all downloads. Nil when it is not among those that are complete.
    @ObservationIgnored var countedByteCount: Int64?

    /// How much a complete file takes; nil for any other.
    var fileByteCount: Int64? { record.state == .finished ? record.byteCount : nil }

    /// Shows what became of the song. Observation tells nobody of a value that stays the same.
    func publish() {
        if track != record.track { track = record.track }
        let state: State = switch record.state {
        case .waiting: transfer == nil ? .waiting : .running
        case .finished: .finished
        case .failed: .failed(failure ?? .refused)
        }
        // Another file has to come.
        if self.state == .finished, state != .finished { progress = 0 }
        if self.state != state { self.state = state }
        let isGone = state == .finished && failure == .gone
        if self.isGone != isGone { self.isGone = isGone }
        let isOnlyCopy = isGone || state == .finished && failure == .missing
        if self.isOnlyCopy != isOnlyCopy { self.isOnlyCopy = isOnlyCopy }
        switch state {
        case .finished: progress = 1
        case .failed: progress = 0
        case .waiting, .running: break
        }
    }

    func show(_ byteCount: Int64) {
        // This may come later than the end.
        guard state == .waiting || state == .running else { return }
        let total = record.totalByteCount ?? record.track.size
        progress = total > 0 ? min(Double(byteCount) / Double(total), 1) : 0
    }
}
