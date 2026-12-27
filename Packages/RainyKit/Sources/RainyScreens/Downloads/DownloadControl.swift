import RainyKit
import RainyModel

/// Something the listener can have on this device.
public enum DownloadItem: Hashable, Sendable {
    /// Also a show.
    case album(Album)
    case playlist(Playlist)
    case favorites
    case song(Track)

    public var target: DownloadTarget {
        switch self {
        case .album(let album): .album(album.id)
        case .playlist(let playlist): .playlist(playlist.id)
        case .favorites: .favorites
        case .song(let track): .song(track.id)
        }
    }
}

public enum DownloadAction: Hashable, Sendable {
    case download, stop, resume
    /// Tries the songs again that could not be had.
    case retry
    case remove
}

/// What a page and a menu say and offer about a download.
public struct DownloadControl: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case absent
        /// On its way, or waiting for its turn.
        case running
        case stopped
        /// Everything is here that can be.
        case finished
    }

    public let status: Status
    /// What a menu offers.
    public let actions: [DownloadAction]

    /// What a button does that has only one.
    public var action: DownloadAction? { status == .finished ? .remove : actions.first }
}

extension Account {
    /// nil when there is nothing to offer. Whoever may not download any more can still stop and remove what is here.
    public func downloadControl(for item: DownloadItem) -> DownloadControl? {
        let (status, actions) = if case .song(let track) = item { state(of: track) } else { state(of: item.target) }
        return actions.isEmpty ? nil : DownloadControl(status: status, actions: actions)
    }

    /// How much of it is here, 0...1. It changes all the time, so only what draws it should read it.
    public func downloadProgress(of item: DownloadItem) -> Double { downloads.progress(of: item.target) }

    private var downloads: Downloads { session.downloads }

    private func state(of target: DownloadTarget) -> (DownloadControl.Status, [DownloadAction]) {
        guard let collection = downloads.collection(target) else {
            return (.absent, downloads.canDownload ? [.download] : [])
        }
        switch collection.state {
        case .running: return (.running, [.stop, .remove])
        case .stopped:
            return (.stopped, downloads.canDownload ? [.resume, .remove] : [.remove])
        case .finished:
            let canRetry = downloads.canDownload && collection.failures.keys.contains(where: \.canRetry)
            return (.finished, canRetry ? [.retry, .remove] : [.remove])
        }
    }

    private func state(of track: Track) -> (DownloadControl.Status, [DownloadAction]) {
        let song = downloads.song(track.id)
        // The server has no file to send of a song that is missing.
        let download: [DownloadAction] = downloads.canDownload && !track.missing ? [.download] : []
        // One that was downloaded by itself is in the list of the downloads, also when it cannot be had.
        let remove: [DownloadAction] = downloads.collection(.song(track.id)) == nil ? [] : [.remove]
        switch song?.state {
        case nil, .failed(.removed): return (.absent, download)
        case .waiting where song?.isStopped == true: return (.absent, download + remove)
        case .waiting, .running: return (.running, [.remove])
        case .finished: return (.finished, [.remove])
        case .failed(.unsupported): return (.absent, remove)
        case .failed: return (.absent, download + remove)
        }
    }

    func perform(_ action: DownloadAction, on item: DownloadItem) {
        switch action {
        case .download, .resume:
            switch item {
            case .album(let album): downloads.download(album)
            case .playlist(let playlist): downloads.download(playlist)
            case .favorites: downloads.downloadFavorites()
            case .song(let track): downloads.download(track)
            }
        case .stop: downloads.stop(item.target)
        case .retry: downloads.retry(item.target)
        case .remove: downloads.remove(item.target)
        }
        switch action {
        case .download, .resume, .retry: onDownloadRequest()
        case .stop, .remove: break
        }
    }

    /// What the menu of a song does. No question comes before this: it is one song. Where it would be lost
    /// (`loss(with:)`), the menu says so itself.
    public func perform(_ action: DownloadAction, on track: Track) { perform(action, on: .song(track)) }
}

extension DownloadFailure {
    /// Whether another try can end in another way.
    var canRetry: Bool {
        switch self {
        case .unsupported, .removed: false
        case .missing, .gone, .unrecognized, .unplayable, .refused: true
        }
    }
}
