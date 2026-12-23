import Foundation

extension TimeInterval {
    /// `3:07` or `1:02:03`.
    var clockText: String {
        let seconds = Duration.seconds(Int(self))
        return seconds.formatted(.time(pattern: self < 3600 ? .minuteSecond : .hourMinuteSecond))
    }

    /// `45 min` or `1 hr, 5 min`, for the length of an album.
    var lengthText: String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = self < 60 ? [.seconds] : [.hours, .minutes]
        return Duration.seconds(Int(self)).formatted(.units(allowed: units, width: .abbreviated))
    }

    /// `3 minutes, 7 seconds`, for VoiceOver.
    var spokenText: String {
        Duration.seconds(Int(self)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}
