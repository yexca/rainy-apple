import Foundation

/// One moment on two clocks. `uptime` never jumps and stands still while the device sleeps, so playback is measured
/// with it. `date` is for the deadlines a listener sees and the times the server gets.
public struct Moment: Equatable, Sendable {
    public var uptime: TimeInterval
    public var date: Date

    public init(uptime: TimeInterval, date: Date) {
        self.uptime = uptime
        self.date = date
    }

    public static var now: Moment { Moment(uptime: ProcessInfo.processInfo.systemUptime, date: .now) }
}

/// Where the current entry is. It changes only when playback starts, stops or jumps; a screen that shows progress asks
/// for the position as often as it draws.
public struct PlaybackClock: Equatable, Sendable {
    /// Entry time when the clock started or stopped last.
    var anchor: TimeInterval = 0
    /// Uptime since when it runs; nil while there is no sound.
    var runningSince: TimeInterval?
    /// The entry's length; the position does not run past it.
    var end: TimeInterval?

    public var isRunning: Bool { runningSince != nil }

    /// Seconds from the start of the entry.
    public func position(at moment: Moment = .now) -> TimeInterval {
        min(anchor + elapsed(at: moment), end ?? .infinity)
    }

    /// Seconds of sound since the clock started.
    func elapsed(at moment: Moment) -> TimeInterval {
        runningSince.map { max(0, moment.uptime - $0) } ?? 0
    }
}
