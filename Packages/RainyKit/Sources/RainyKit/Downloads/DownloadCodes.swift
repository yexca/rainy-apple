import RainyAPI
import RainyModel
import RainyStore

/// What the listener can have on this device.
public enum DownloadTarget: Hashable, Sendable {
    /// Also a show.
    case album(Album.ID)
    case playlist(Playlist.ID)
    /// The songs with a star.
    case favorites
    case song(Track.ID)
}

/// Why a song is not on this device, or what is wrong with it.
public enum DownloadFailure: String, Sendable {
    /// The server has the song but not its file. When the library changes, it is tried again.
    case missing
    /// The server does not have the song any more, or this account may not hear it.
    case gone
    /// This device cannot play the format, and the server does not tell when a converted file is complete.
    case unsupported
    /// What the server sent is no music.
    case unrecognized
    /// The file did not play, and neither did the one that took its place.
    case unplayable
    /// The listener removed the song and keeps the album or the list that has it.
    case removed
    /// The server refused for another reason.
    case refused
}

/// Why nothing is downloaded at the moment.
public enum DownloadPause: Sendable {
    /// The server does not answer, or it has a problem. This is tried again without the listener.
    case noAnswer
    /// There is only a network that the settings do not allow.
    case needsWiFi
    /// The same, because the network is in Low Data Mode.
    case lowDataMode
    /// Less than 1 GB would be left on the device.
    case noSpace
    /// The device cannot keep files.
    case noStorage
    /// The account may not download, or not any more.
    case notAllowed
    /// The session is over.
    case signedOut
}

/// What came, and what is still to come, since nothing was on its way.
public struct DownloadTally: Equatable, Sendable {
    public let songCount: Int
    /// The songs that nobody waits for any more: they are here, or cannot be had.
    public let endedCount: Int
    /// The same with what is here of the others: 1.5 when the second song is half here.
    public let done: Double

    /// 0...1.
    public var progress: Double { done / Double(songCount) }
}

extension DownloadTarget {
    var collection: Collection {
        switch self {
        case .album(let id): Collection(.album, id.rawValue)
        case .playlist(let id): Collection(.playlist, id.rawValue)
        case .favorites: Collection(.favorites)
        case .song(let id): Collection(.track, id.rawValue)
        }
    }

    /// The request whose answer is its page. A single song has none.
    var page: String? {
        switch self {
        case .album(let id): Endpoint.album(id).key
        case .playlist(let id): Endpoint.playlist(id).key
        case .favorites: Endpoint.starred.key
        case .song: nil
        }
    }

    init(_ collection: Collection) {
        self = switch collection.kind {
        case .album: .album(Album.ID(collection.itemId))
        case .playlist: .playlist(Playlist.ID(collection.itemId))
        case .favorites: .favorites
        case .track: .song(Track.ID(collection.itemId))
        }
    }
}
