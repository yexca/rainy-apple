/// Where the listener wants to see the mascot. It belongs to the device, not to an account.
public struct MascotSettings: Equatable, Sendable {
    /// In place of missing pictures, on empty pages, with errors, and when signing in.
    public var showsIllustrations = true
    /// In the corner of a wide window.
    public var showsCompanion = true

    public init() {}
}

// Another version of the app may have written them: what is missing or not known leaves the default.
extension MascotSettings: Codable {
    private enum CodingKeys: CodingKey { case showsIllustrations, showsCompanion }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let stored = try? values.decode(Bool.self, forKey: .showsIllustrations) { showsIllustrations = stored }
        if let stored = try? values.decode(Bool.self, forKey: .showsCompanion) { showsCompanion = stored }
    }
}
