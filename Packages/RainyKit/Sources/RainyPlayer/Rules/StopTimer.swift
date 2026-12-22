import Foundation

/// The two timers that stop playback. Whether and after how many minutes the listener counts as away is a setting.
public struct StopTimer: Equatable, Sendable {
    public enum Sleep: Equatable, Sendable {
        case at(Date)
        case endOfEntry
    }

    public enum Part: Equatable, Sendable { case sleep, away }

    public internal(set) var sleep: Sleep?
    /// When the listener counts as away; nil while that is off or waits for the next activity.
    public internal(set) var awayAt: Date?

    /// The volume fades out over this many seconds before the stop.
    static let fade: TimeInterval = 10
}

extension StopTimer {
    mutating func sleep(minutes: Int, from now: Date) {
        sleep = .at(now + TimeInterval(minutes.clamped(to: 1...1440)) * 60)
    }

    /// Moves a running sleep timer; one that stops at the end of the entry stays as it is.
    mutating func extendSleep(minutes: Int, from now: Date) {
        guard case .at(let date) = sleep else { return }
        sleep = .at(max(date, now) + TimeInterval(minutes) * 60)
    }

    /// The listener did something: counting starts again.
    mutating func noteActivity(awayAfter minutes: Int, at now: Date) {
        let next = now + TimeInterval(minutes) * 60
        // Activity comes in bursts, such as a moving pointer. A few seconds are not worth a change.
        if let awayAt, abs(next.timeIntervalSince(awayAt)) < 5 { return }
        awayAt = next
    }

    /// The next stop at a time of day.
    var deadline: Date? {
        if case .at(let date) = sleep { min(date, awayAt ?? date) } else { awayAt }
    }

    func due(at now: Date) -> Part? {
        if case .at(let date) = sleep, date.timeIntervalSince(now).isDue(at: 0) { return .sleep }
        if let awayAt, awayAt.timeIntervalSince(now).isDue(at: 0) { return .away }
        return nil
    }

    /// A sleep timer is done after it stopped playback; the other one waits for the next activity.
    mutating func expire(_ part: Part) {
        switch part {
        case .sleep: sleep = nil
        case .away: awayAt = nil
        }
    }
}
