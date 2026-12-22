import Foundation
import RainyModel

/// One signed-in account on one server.
public struct Credential: Identifiable, Hashable, Codable, Sendable {
    /// Made on this device. What the device keeps for an account belongs to this id, so signing in again keeps it.
    public let id: UUID
    public let address: ServerAddress
    public let userId: User.ID
    public let username: String
    /// Nil on a demo server, where nobody signs in.
    public let token: SessionToken?

    public init(id: UUID, address: ServerAddress, userId: User.ID, username: String, token: SessionToken?) {
        self.id = id
        self.address = address
        self.userId = userId
        self.username = username
        self.token = token
    }
}

/// The secret of a session. It does not show itself, so whatever holds one can be printed.
///
/// Encoding is the exception: it writes the token, for the Keychain.
public struct SessionToken: Hashable, Codable, Sendable {
    let value: String

    public init(_ value: String) { self.value = value }
}

extension SessionToken: CustomStringConvertible, CustomReflectable {
    public var description: String { "SessionToken" }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
