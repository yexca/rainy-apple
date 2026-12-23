import Foundation
import RainyAPI

/// A short word on what the app just did, or could not do.
public struct Notice: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case playingNext
        case addedToQueue
        case addedToPlaylist(name: String)
        case playlistDeleted(name: String)
        /// The playlist is not what the listener saw any more, so their change was not sent.
        case playlistChangedElsewhere
        /// The collection has no song that can be played.
        case nothingToPlay
        case failed(APIError)
        /// The account could not be removed from this device, so it is still signed in.
        case notSignedOut(CredentialStoreError)
    }

    public let id = UUID()
    public let kind: Kind

    public static func == (one: Self, other: Self) -> Bool { one.id == other.id }
}
