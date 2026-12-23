import Foundation
import Observation

/// A playlist that is not there yet, while the listener names it.
@MainActor @Observable
public final class NewPlaylist {
    /// The listener is being asked for the name.
    public var isAsking = false
    public var name = ""
    public private(set) var isCreating = false

    public init() {}

    public var hasName: Bool { !trimmedName.isEmpty }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The name stays until the server has the playlist, so that it need not be typed again.
    /// - Parameter songs: What the playlist starts with.
    /// - Returns: Whether it is there now.
    public func create(with songs: SongsToAdd? = nil, for account: Account) async -> Bool {
        guard hasName, !isCreating else { return false }
        isCreating = true
        defer { isCreating = false }
        guard await account.createPlaylist(named: trimmedName, with: songs) else { return false }
        name = ""
        return true
    }
}
