import RainyAPI

/// What the server said to a star that was set or removed here.
public struct StarAnswer: Sendable {
    /// An `annotationType`.
    public let type: String
    public let id: String
    public let isOn: Bool
    /// Why it did not take the change, which is then undone; nil when it did.
    public let refusal: APIError?
}
