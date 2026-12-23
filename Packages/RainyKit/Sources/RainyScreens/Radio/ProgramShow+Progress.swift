import RainyModel

extension ProgramShow {
    /// How far the listener is in the whole show.
    public enum Progress: Equatable, Sendable {
        /// Nothing worth a word: new, or some episodes are played and none is started.
        case open
        case inProgress(episodes: Int)
        case allPlayed
    }

    public var progress: Progress {
        if inProgress > 0 { return .inProgress(episodes: inProgress) }
        return episodes > 0 && played >= episodes ? .allPlayed : .open
    }
}
