import RainyModel

extension Endpoint where Response == AuthStatus {
    /// What the server is, who is signed in, and whether they may download now.
    public static var status: Self { Self("auth", "status") }
}

extension Endpoint where Response == User {
    public static var me: Self { Self("me") }
}

extension Endpoint where Response == Void {
    /// Ends the session on the server.
    public static var logout: Self { Self("auth", "logout", method: .post) }
}
