import RainyModel

/// The kinds of songs on the home page, in their order.
public enum PickKind: Hashable, CaseIterable, Sendable {
    case quick, tryNew, onRepeat, rediscover

    /// Whether the server picks others when it is asked again.
    public var isRandom: Bool { self != .onRepeat }
}

/// Why a song was picked that the listener never heard.
public enum PickReason: Equatable, Sendable {
    case newArtist, rareArtist
    case newGenre(String), rareGenre(String)

    /// nil for a reason this version does not know.
    init?(_ reason: SongPicks.Reason) {
        switch reason.kind {
        case .newArtist: self = .newArtist
        case .rareArtist: self = .rareArtist
        case .newGenre where !reason.name.isEmpty: self = .newGenre(reason.name)
        case .rareGenre where !reason.name.isEmpty: self = .rareGenre(reason.name)
        default: return nil
        }
    }
}

extension SongPicks {
    public func tracks(_ kind: PickKind) -> [Track] {
        switch kind {
        case .quick: quick
        case .tryNew: tryNew
        case .onRepeat: onRepeat
        case .rediscover: rediscover
        }
    }
}
