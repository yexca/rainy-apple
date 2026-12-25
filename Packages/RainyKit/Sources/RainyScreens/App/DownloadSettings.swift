/// What the listener chose for downloads.
public struct DownloadSettings: Equatable, Sendable {
    /// Also over personal hotspots, and over any network in Low Data Mode.
    public var usesCellular = false

    public init() {}
}

extension DownloadSettings: Codable {
    private enum CodingKeys: CodingKey { case usesCellular }

    /// What an older version did not know yet has its default.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        usesCellular = try values.decodeIfPresent(Bool.self, forKey: .usesCellular) ?? usesCellular
    }
}
