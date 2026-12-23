import Observation

/// Which part of the radio page the listener looks at. `Navigator` keeps it while the page is open.
@MainActor @Observable
public final class RadioModel {
    public enum Column: Hashable, Sendable { case programs, stations }

    public var column = Column.programs

    public init() {}
}
