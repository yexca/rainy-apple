import Foundation

/// The day and the week a moment belongs to, where the listener is. The mixes change with them.
public struct MixPeriod: Hashable, Sendable {
    public let day: PartialDate
    /// The Monday.
    public let week: PartialDate
    public let timeZone: TimeZone
    /// When the next day begins.
    public let end: Date

    public init(at now: Date, in timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // Not every day has 24 hours.
        let start = calendar.startOfDay(for: now)
        end = calendar.dateInterval(of: .day, for: now)?.end ?? start + 86_400
        self.timeZone = timeZone
        day = PartialDate(day: calendar.dateComponents([.year, .month, .day], from: now))
        // Sunday is 1.
        let daysSinceMonday = (calendar.component(.weekday, from: now) + 5) % 7
        week = day.adding(days: -daysSinceMonday)
    }

    func start(of kind: Mix.Kind) -> PartialDate {
        switch kind {
        case .daily: day
        case .weekly: week
        }
    }
}
