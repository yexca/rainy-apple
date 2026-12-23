import Foundation
import Testing
@testable import RainyModel
@testable import RainyScreens

struct ListeningPeriodTests {
    private static let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private static let berlin = TimeZone(identifier: "Europe/Berlin")!
    /// Its clocks go forward at midnight, so a day in April begins at one o'clock.
    private static let cairo = TimeZone(identifier: "Africa/Cairo")!

    private func today(_ now: String, _ timeZone: TimeZone = tokyo) throws -> Today {
        Today(at: try Date(now, strategy: .iso8601), in: timeZone)
    }

    private static let starts: [(ListeningPeriod, String, TimeZone, String?, String?)] = [
        (.days(7), "2026-10-02T11:00:00Z", tokyo, "2026-09-25T15:00:00Z", nil),
        (.days(30), "2026-10-02T11:00:00Z", tokyo, "2026-09-02T15:00:00Z", nil),
        // The turn of a year, and of a day in one time zone only.
        (.days(30), "2027-01-10T16:00:00Z", tokyo, "2026-12-12T15:00:00Z", nil),
        (.days(30), "2027-01-10T16:00:00Z", .gmt, "2026-12-12T00:00:00Z", nil),
        (.months(12), "2026-12-31T15:00:00Z", tokyo, "2026-01-31T15:00:00Z", nil),
        (.months(12), "2026-12-31T14:59:59Z", tokyo, "2025-12-31T15:00:00Z", nil),
        (.allTime, "2026-10-02T11:00:00Z", tokyo, nil, nil),
        (.month(CalendarMonth(year: 2026, month: 12)), "2027-03-31T00:00:00Z", tokyo,
         "2026-11-30T15:00:00Z", "2026-12-31T15:00:00Z"),
        (.month(CalendarMonth(year: 2028, month: 2)), "2028-03-31T00:00:00Z", .gmt,
         "2028-02-01T00:00:00Z", "2028-03-01T00:00:00Z"),
        (.year(2026), "2027-03-31T00:00:00Z", tokyo, "2025-12-31T15:00:00Z", "2026-12-31T15:00:00Z"),
        // Summer time begins and ends within these.
        (.days(7), "2026-10-27T12:00:00Z", berlin, "2026-10-20T22:00:00Z", nil),
        (.month(CalendarMonth(year: 2026, month: 3)), "2026-04-10T12:00:00Z", berlin,
         "2026-02-28T23:00:00Z", "2026-03-31T22:00:00Z"),
        // The first day has no midnight, or this one.
        (.days(7), "2026-04-30T12:00:00Z", cairo, "2026-04-23T22:00:00Z", nil),
        (.days(7), "2026-04-24T12:00:00Z", cairo, "2026-04-17T22:00:00Z", nil)
    ]

    @Test(arguments: starts)
    func aPeriodBeginsAtTheListenersMidnight(
        period: ListeningPeriod, now: String, timeZone: TimeZone, from: String?, to: String?
    ) throws {
        let bounds = period.bounds(on: try today(now, timeZone))
        #expect(bounds.from == (try from.map { try Date($0, strategy: .iso8601) }))
        #expect(bounds.to == (try to.map { try Date($0, strategy: .iso8601) }))
    }

    @Test func periodsUntilNowTellTheirDays() throws {
        let today = try today("2026-10-02T11:00:00Z")
        let end = try #require(PartialDate(tag: "2026-10-02"))
        let firstPlay = try Date("2026-08-31T15:00:00Z", strategy: .iso8601)
        func first(_ period: ListeningPeriod, since firstPlay: Date?) -> PartialDate? {
            let days = period.covered(on: today, since: firstPlay)
            #expect(days == nil || days?.upperBound == end)
            return days?.lowerBound
        }
        #expect(first(.days(7), since: nil) == PartialDate(tag: "2026-09-26"))
        #expect(first(.months(12), since: firstPlay) == PartialDate(tag: "2025-11-01"))
        #expect(first(.allTime, since: firstPlay) == PartialDate(tag: "2026-09-01"))
        #expect(first(.allTime, since: nil) == nil)
        #expect(first(.year(2026), since: firstPlay) == nil)
        #expect(first(.month(today.month), since: firstPlay) == nil)
        // The clock of the device may be behind the server's.
        #expect(first(.allTime, since: firstPlay + 60 * 86_400) == end)
    }

    @Test func onlyMonthsSinceTheFirstPlayAreThere() throws {
        let span = ListeningSpan(
            since: try Date("2024-11-30T15:00:00Z", strategy: .iso8601), on: try today("2026-02-10T00:00:00Z")
        )
        func month(_ year: Int, _ month: Int) -> ListeningPeriod { .month(CalendarMonth(year: year, month: month)) }
        #expect(span.years == [2026, 2025, 2024])
        #expect(!span.contains(month(2024, 11)), "It was December already where the listener is")
        #expect(span.contains(month(2024, 12)))
        #expect(span.contains(month(2026, 2)))
        #expect(!span.contains(month(2026, 3)))
        #expect(span.contains(.days(90)))

        #expect(span.neighbor(of: month(2024, 12), -1) == nil)
        #expect(span.neighbor(of: month(2024, 12), 1) == month(2025, 1))
        #expect(span.neighbor(of: month(2026, 1), -1) == month(2025, 12))
        #expect(span.neighbor(of: month(2026, 2), 1) == nil)
        #expect(span.neighbor(of: .year(2025), -1) == .year(2024))
        #expect(span.neighbor(of: .year(2024), -1) == nil)
        #expect(span.neighbor(of: .year(2026), 1) == nil)
        #expect(span.neighbor(of: .days(30), -1) == nil)
    }

    @Test func withoutPlaysThereIsOnlyThisMonth() throws {
        let today = try today("2026-02-10T00:00:00Z")
        for firstPlay in [nil, Date.distantFuture] {
            let span = ListeningSpan(since: firstPlay, on: today)
            #expect(span.years == [2026])
            #expect(span.contains(.month(today.month)))
            #expect(!span.contains(.month(today.month.adding(-1))))
        }
    }
}
