import Foundation
import Testing
@testable import RainyScreens

struct TodayTests {
    private static let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private static let berlin = TimeZone(identifier: "Europe/Berlin")!
    private static let honolulu = TimeZone(identifier: "Pacific/Honolulu")!

    @Test(arguments: [
        // A Sunday, a Monday, and the turn of a year.
        ("2026-10-04T14:59:59Z", tokyo, "2026-10-04", "2026-09-28", "2026-10-04T15:00:00Z"),
        ("2026-10-04T15:00:00Z", tokyo, "2026-10-05", "2026-10-05", "2026-10-05T15:00:00Z"),
        ("2026-10-04T15:00:00Z", honolulu, "2026-10-04", "2026-09-28", "2026-10-05T10:00:00Z"),
        ("2027-01-01T12:00:00Z", .gmt, "2027-01-01", "2026-12-28", "2027-01-02T00:00:00Z"),
        // This day has 25 hours, and this one 23.
        ("2026-10-24T22:00:00Z", berlin, "2026-10-25", "2026-10-19", "2026-10-25T23:00:00Z"),
        ("2026-03-28T23:00:00Z", berlin, "2026-03-29", "2026-03-23", "2026-03-29T22:00:00Z")
    ])
    func theDayAndTheWeekAreTheListeners(
        now: String, timeZone: TimeZone, day: String, week: String, end: String
    ) throws {
        let today = Today(at: try Date(now, strategy: .iso8601), in: timeZone)
        #expect(today.day == PartialDate(tag: day))
        #expect(today.week == PartialDate(tag: week))
        #expect(today.end == (try Date(end, strategy: .iso8601)))
    }

    @Test(arguments: [
        ("2026-10-31T14:59:59Z", nil), ("2026-10-31T15:00:00Z", CalendarMonth(year: 2026, month: 10)),
        ("2026-11-07T14:59:59Z", CalendarMonth(year: 2026, month: 10)), ("2026-11-07T15:00:00Z", nil),
        ("2027-01-01T00:00:00Z", CalendarMonth(year: 2026, month: 12))
    ])
    func theFirstWeekOfAMonthLooksBack(now: String, month: CalendarMonth?) throws {
        #expect(Today(at: try Date(now, strategy: .iso8601), in: Self.tokyo).monthToRecap == month)
    }
}
