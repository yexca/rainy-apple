/// Counts what the server took of how far the listener is. What was loaded of it before a change is out of date.
public struct ListeningProgress: Hashable, Sendable {
    enum Change: Sendable { case position, play }

    /// Positions in episodes that were saved or removed.
    public private(set) var positions = 0
    public private(set) var plays = 0

    public init() {}

    mutating func note(_ change: Change) {
        switch change {
        case .position: positions += 1
        case .play: plays += 1
        }
    }
}
