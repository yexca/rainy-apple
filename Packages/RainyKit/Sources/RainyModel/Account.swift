import Foundation

public struct User: Identifiable, Hashable, Codable, Sendable {
    public var id: EntityID<User>
    public var username = ""
    public var displayName = ""
    public var isAdmin = false
    public var canManage = false
    /// The user's role only; `AuthStatus.mayDownload` says whether downloads work now.
    public var canDownload = false
    public var twoFactor = false

    public init(id: ID, username: String) {
        self.id = id
        self.username = username
    }
}

public struct AuthStatus: Hashable, Decodable, Sendable {
    /// False until the first account exists; the web app sets the server up.
    public var initialized = false
    /// Nil when signed out.
    public var user: User?
    /// `v0.4.4`, or `dev` for a local build.
    public var version = ""
    /// Every request is the read-only demo account; nobody signs in.
    public var demo = false
    public var mayDownload = false
}
