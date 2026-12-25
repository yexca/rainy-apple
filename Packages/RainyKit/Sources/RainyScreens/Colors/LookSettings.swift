/// What the listener chose for the look of the app.
public struct LookSettings: Equatable, Sendable {
    /// Covers color the whole app, and not only Now Playing.
    public var isImmersive = true

    public init() {}
}

extension LookSettings: Codable {
    private enum CodingKeys: CodingKey { case isImmersive }

    /// What an older version did not know yet has its default.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isImmersive = try values.decodeIfPresent(Bool.self, forKey: .isImmersive) ?? isImmersive
    }
}
