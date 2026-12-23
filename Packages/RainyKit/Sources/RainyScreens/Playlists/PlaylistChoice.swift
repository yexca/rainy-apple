import Observation
import RainyModel

/// Songs that wait for the listener to choose their playlist. A choice is over only when the server has them: until
/// then the listener stays where they are, and can choose again.
@MainActor @Observable
public final class PlaylistChoice {
    /// Gets the songs as its first ones.
    public let new = NewPlaylist()
    /// The playlist that the songs are on their way to.
    public private(set) var target: Playlist.ID?
    private let songs: SongsToAdd

    public init(_ songs: SongsToAdd) { self.songs = songs }

    public var isAdding: Bool { target != nil || new.isCreating }

    /// - Returns: Whether the server has the songs now.
    public func add(to playlist: Playlist, with account: Account) async -> Bool {
        guard !isAdding else { return false }
        target = playlist.id
        defer { target = nil }
        return await account.add(songs, to: playlist)
    }

    /// - Returns: Whether the server has the new playlist with the songs now.
    public func create(with account: Account) async -> Bool {
        guard !isAdding else { return false }
        return await new.create(with: songs, for: account)
    }
}
