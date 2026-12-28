import Foundation
import RainyAPI

/// A short word on what the app just did, or could not do.
public struct Notice: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case playingNext
        case addedToQueue
        case addedToPlaylist(name: String)
        /// The songs are not in the playlist. This is also said when the session is over: the screen that asks for the
        /// password does not tell what became of them.
        case notAddedToPlaylist(name: String, APIError)
        /// Likewise.
        case playlistNotCreated(name: String, APIError)
        case playlistDeleted(name: String)
        /// The playlist is not what the listener saw any more, so their change was not sent.
        case playlistChangedElsewhere
        /// The collection has no song that can be played.
        case nothingToPlay
        /// The server knows no song like the one the listener chose.
        case nothingSimilar
        /// The listener hid the mascot in the corner, and may want to know how she comes back.
        case companionHidden
        case failed(APIError)
        /// The account could not be removed from this device, so it is still signed in.
        case notSignedOut(CredentialStoreError)
    }

    public let id = UUID()
    public let kind: Kind

    public static func == (one: Self, other: Self) -> Bool { one.id == other.id }
}
