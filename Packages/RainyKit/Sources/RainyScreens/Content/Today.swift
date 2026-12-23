import Foundation

/// The day, the week, and the month a moment belongs to, where the listener is. What is made for the listener changes
/// with them.
public struct Today: Hashable, Sendable {
    public let day: PartialDate
    /// The Monday.
    public let week: PartialDate
    public let month: CalendarMonth
    public let timeZone: TimeZone
    /// When the next day begins.
    public let end: Date

    public init(at now: Date, in timeZone: TimeZone) {
        let calendar = Calendar.gregorian(in: timeZone)
        // Not every day has 24 hours.
        let start = calendar.startOfDay(for: now)
        end = calendar.dateInterval(of: .day, for: now)?.end ?? start + 86_400
        self.timeZone = timeZone
        day = PartialDate(of: now, in: timeZone)
        month = CalendarMonth(of: now, in: timeZone)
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

    /// The month to look back at. Only its first week looks back at the month before.
    var monthToRecap: CalendarMonth? {
        guard let day = day.day, day <= 7 else { return nil }
        return month.adding(-1)
    }
}
