import RainyKit
import RainyModel
import RainyPlayer

// MARK: - What can play

extension Account {
    /// Whether this device has the song.
    public func isHere(_ track: Track) -> Bool {
        switch session.downloads.song(track.id)?.state {
        // The file goes a moment later.
        case nil, .failed(.removed): false
        // A song that comes once more plays from the old file until then.
        case .waiting, .running, .finished, .failed: player.hasFile(track)
        }
    }

    /// Whether the server lost the file of a song and this device does not have it either.
    public func isLost(_ track: Track) -> Bool { track.missing && !isHere(track) }

    /// Whether a song can play as things are.
    public func canPlay(_ track: Track) -> Bool { player.isOffline || track.missing ? isHere(track) : true }

    public func canPlay(_ tracks: [Track]) -> Bool { tracks.contains { canPlay($0) } }

    /// The same for what is in the queue: a song inside a file needs that file, and a station only a network.
    public func canPlay(_ entry: QueueEntry) -> Bool { entry.track.map(canPlay) ?? player.hasNetwork }
}

// MARK: - The settings

/// Why nothing can be downloaded, whatever the network is.
public enum DownloadObstacle: Equatable, Sendable {
    /// A demo server gives no downloads.
    case demo
    case notAllowed
    case noSpace, noStorage

    /// Whether only somebody else can change it.
    public var isFinal: Bool { self == .demo || self == .notAllowed }
}

extension Account {
    /// nil also as long as nobody knows.
    public var downloadObstacle: DownloadObstacle? {
        if isReadOnly { return .demo }
        if session.downloads.mayDownload == false { return .notAllowed }
        return switch session.downloads.pause {
        case .noSpace: .noSpace
        case .noStorage: .noStorage
        case .noAnswer, .needsWiFi, .lowDataMode, .notAllowed, .signedOut, nil: nil
        }
    }

    /// What would be lost with all downloads.
    public var lossWithDownloads: DownloadLoss { session.downloads.onlyCopies.isEmpty ? .nothing : .some }

    public func removeAllDownloads() { session.downloads.removeAll() }
}

// MARK: - The mark of a song

public enum DownloadMark: Equatable, Sendable {
    case here
    /// On its way, or waiting for its turn; 0...1.
    case coming(Double)
}

extension Account {
    /// What the row of a song shows. It reads only what is about this song, so that no other row is drawn again.
    public func downloadMark(of track: Track.ID) -> DownloadMark? {
        guard let song = session.downloads.song(track) else { return nil }
        return switch song.state {
        case .finished: .here
        case .waiting where song.isStopped: nil
        case .waiting, .running: .coming(song.progress)
        case .failed: nil
        }
    }
}

// MARK: - The page of the downloads

/// What is on its way at the moment.
public struct DownloadActivity: Equatable, Sendable {
    /// 0...1.
    public let progress: Double
    public let remaining: Int
    /// Why nothing moves. nil while something does.
    public let pause: DownloadPause?
    /// Whether it makes sense that the listener tries again. In the other cases, something else has to change first.
    public var canRetry: Bool {
        switch pause {
        case .noAnswer, .noSpace, .noStorage, .notAllowed: true
        case .needsWiFi, .lowDataMode, .signedOut, nil: false
        }
    }
}

extension Account {
    /// Whether the library has a section for the downloads: one can be made, or there are some.
    public var hasDownloads: Bool { session.downloads.canDownload || hasSomeDownloads }

    /// Whether the listener wants anything on this device, no matter how much of it is here.
    public var hasSomeDownloads: Bool { !session.downloads.collections.isEmpty }

    /// nil when nothing is on its way.
    public var downloadActivity: DownloadActivity? {
        let downloads = session.downloads
        guard let progress = downloads.progress else { return nil }
        return DownloadActivity(
            progress: progress, remaining: downloads.running.count + downloads.waitingCount,
            pause: downloads.running.isEmpty ? downloads.pause : nil
        )
    }

    /// The same as a `downloadActivity` without a pause, but only news when it changes, and not with every piece.
    public var isDownloading: Bool {
        let downloads = session.downloads
        return !downloads.running.isEmpty || downloads.waitingCount > 0 && downloads.pause == nil
    }

    /// The albums, shows, and lists that are downloaded as a whole, the latest one first.
    public var downloadedCollections: [CollectionDownload] {
        session.downloads.collections.reversed().filter { $0.songOfItsOwn == nil }
    }

    /// The songs that were downloaded by themselves, the latest one first.
    public var downloadedSongs: [SongDownload] {
        session.downloads.collections.reversed().compactMap { $0.songOfItsOwn.flatMap(session.downloads.song) }
    }

    /// The songs that the server does not have and no page would show: the usual page of an album or a list has only
    /// what the server has.
    public var songsOnlyHere: [SongDownload] {
        let downloads = session.downloads
        guard !downloads.onlyCopies.isEmpty else { return [] }
        let shown = Set(downloads.collections.filter { $0.isGone || $0.songOfItsOwn != nil }.flatMap(\.songs))
        return downloads.onlyCopies.filter { !shown.contains($0.id) }
    }

    /// Plays everything that is on this device.
    public func playDownloads(shuffled: Bool) { play(session.downloads.finishedTracks, shuffled: shuffled) }

    public func retryDownloads() {
        session.downloads.retry()
        onDownloadRequest()
    }

    /// What is on this device.
    public var downloadedCount: Int { session.downloads.finishedCount }
    public var downloadedByteCount: Int64 { session.downloads.byteCount }

    /// The songs of a download in the order they play, also those that are not here.
    public func downloadedTracks(of target: DownloadTarget) -> [Track] {
        let tracks = session.downloads.tracks(of: target)
        let isShow = session.downloads.collection(target)?.album?.program == true
        return isShow ? Show(tracks).episodes : tracks
    }

    /// Plays what this device has of a download, whatever the server says about it.
    /// - Parameter index: The song the listener chose, in `downloadedTracks`.
    public func playDownload(_ target: DownloadTarget, from index: Int? = nil, shuffled: Bool? = nil) {
        let tracks = downloadedTracks(of: target)
        let here = tracks.indices.filter { isHere(tracks[$0]) }
        play(here.map { tracks[$0] }, from: index.flatMap(here.firstIndex), shuffled: shuffled)
    }
}

extension CollectionDownload {
    fileprivate nonisolated var songOfItsOwn: Track.ID? { if case .song(let id) = target { id } else { nil } }

    public var item: DownloadItem {
        switch target {
        case .album(let id): .album(album ?? Album(id: id))
        case .playlist(let id): .playlist(playlist ?? Playlist(id: id))
        case .favorites: .favorites
        case .song(let id): .song(Track(id: id))
        }
    }

    /// Where a tap leads. The usual page asks the server, and shows nothing when that has it no more.
    public var page: Destination? {
        switch target {
        case .album where isGone, .playlist where isGone: .download(target)
        case .album(let id): .album(id)
        case .playlist(let id): .playlist(id)
        case .favorites: .section(.favorites)
        case .song: nil
        }
    }

    /// Why some songs are not here, and how many. The reason with the most comes first.
    public var problems: [(reason: DownloadFailure, count: Int)] {
        failures.map { ($0.key, $0.value) }.sorted { ($1.count, $0.reason.rawValue) < ($0.count, $1.reason.rawValue) }
    }
}
