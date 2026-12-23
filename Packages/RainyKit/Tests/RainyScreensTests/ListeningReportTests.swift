import Foundation
import Testing
@testable import RainyModel
@testable import RainyScreens

struct ListeningClockTests {
    private static func clock(_ plays: [ListeningClock.Cell: Int]) -> ListeningClock {
        var hours = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        for (cell, count) in plays { hours[cell.weekday][cell.hour] = count }
        return ListeningClock(hours)
    }

    private static func cell(_ weekday: Int, _ hour: Int) -> ListeningClock.Cell { .init(weekday: weekday, hour: hour) }

    @Test func theHabitIsOfAllDaysAndThePeakOfOneHour() {
        // Tuesday has the most plays, nine in the evening is the most common hour, and Friday at noon the busiest.
        let clock = Self.clock([
            Self.cell(1, 7): 4, Self.cell(1, 21): 4, Self.cell(3, 21): 3, Self.cell(4, 12): 6
        ])
        #expect(clock.habit == Self.cell(1, 21))
        #expect(clock.peak == Self.cell(4, 12))
        #expect(clock.total(on: 1) == 8)
        #expect(clock.peakHour(on: 1) == 7)
        #expect(clock.peakHour(on: 0) == nil)
        let empty = Self.clock([:])
        #expect(empty.habit == nil)
        #expect(empty.peak == nil)
    }

    @Test(arguments: [(0, 0), (1, 1), (6, 1), (7, 2), (25, 2), (26, 3), (56, 3), (57, 4), (100, 4)])
    func anHourWithFewPlaysIsStillSeen(plays: Int, level: Int) {
        let clock = Self.clock([Self.cell(0, 0): plays, Self.cell(6, 23): 100])
        #expect(clock.level(of: Self.cell(0, 0)) == level)
    }

    @Test func anIncompleteAnswerHasNoHoles() {
        let clock = ListeningClock([[1]])
        #expect(clock[Self.cell(0, 0)] == 1)
        #expect(clock[Self.cell(6, 23)] == 0)
    }

    @Test func theWeekBeginsWhereTheListenerIsUsedToIt() {
        #expect(ListeningClock.weekdays(startingOn: 1) == [6, 0, 1, 2, 3, 4, 5])
        #expect(ListeningClock.weekdays(startingOn: 2) == [0, 1, 2, 3, 4, 5, 6])
        #expect(ListeningClock.weekdays(startingOn: 7) == [5, 6, 0, 1, 2, 3, 4])
    }
}

struct ListeningOverviewTests {
    private static let berlin = TimeZone(identifier: "Europe/Berlin")!

    private func overview(
        plays: Int = 0, duration: TimeInterval = 0, from: String? = nil, to: String? = nil,
        _ change: (inout ListeningReport) -> Void = { _ in }
    ) throws -> ListeningOverview {
        var report = try JSONDecoder().decode(ListeningReport.self, from: Data("{}".utf8))
        var totals = ListeningReport.Totals()
        (totals.plays, totals.duration) = (plays, duration)
        report.totals = totals
        report.from = try from.map { try Date($0, strategy: .iso8601) }
        report.to = try to.map { try Date($0, strategy: .iso8601) }
        change(&report)
        return ListeningOverview(report, of: .days(30), in: Self.berlin)
    }

    private func change(from previous: (Int, Double)?, to current: (Int, Double)) throws -> ListeningOverview {
        try overview(plays: current.0, duration: current.1) {
            $0.previous = previous.map { plays, duration in
                var totals = ListeningReport.Totals()
                (totals.plays, totals.duration) = (plays, duration)
                return totals
            }
        }
    }

    @Test func aChangeNeedsSomethingToCompareWith() throws {
        let less = try change(from: (300, 1000), to: (200, 1500)).change
        #expect(less.plays == -0.33)
        #expect(less.duration == 0.5)
        #expect(try change(from: (3000, 1), to: (3001, 1)).change.plays == 0)
        #expect(try change(from: (0, 0), to: (200, 1500)).change == (nil, nil))
        #expect(try change(from: nil, to: (200, 1500)).change == (nil, nil))
    }

    /// October has a day with 25 hours, and the end is not a part of it.
    @Test(arguments: [
        ("2026-09-30T22:00:00Z", "2026-10-31T23:00:00Z", 31),
        ("2026-10-24T21:59:59Z", "2026-10-24T22:00:00Z", 1),
        ("2026-10-24T21:59:59Z", "2026-10-24T22:00:01Z", 2)
    ])
    func everyDayCounts(from: String, to: String, days: Int) throws {
        #expect(try overview(plays: 62, from: from, to: to).playsPerDay == 62 / Double(days))
    }

    @Test func aReportWithoutTimesIsAboutOneDay() throws {
        #expect(try overview(plays: 3).playsPerDay == 3)
    }

    @Test func aMomentIsInTheBarThatBeganBeforeIt() throws {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let overview = try overview {
            $0.timeline = [0, 100, 200].map { seconds in
                var interval = ListeningReport.Interval()
                (interval.start, interval.plays) = (start + seconds, Int(seconds))
                return interval
            } + [ListeningReport.Interval()]
        }
        #expect(overview.timeline.count == 3)
        #expect(overview.interval(at: start - 1)?.plays == 0)
        #expect(overview.interval(at: start + 199)?.plays == 100)
        #expect(overview.interval(at: start + 1000)?.plays == 200)
    }
}

struct HistoryDayTests {
    private static let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func play(_ id: Int64, at time: String?) throws -> Play {
        Play(id: id, playedAt: try time.map { try Date($0, strategy: .iso8601) })
    }

    @Test func playsAreInTheListenersDays() throws {
        let plays = [
            try play(5, at: "2026-10-02T15:00:00Z"), try play(4, at: "2026-10-02T14:59:59Z"), try play(3, at: nil),
            try play(2, at: "2026-10-01T15:00:00Z"), try play(1, at: "2026-09-30T00:00:00Z")
        ]
        let days = plays.days(in: Self.tokyo)
        #expect(days.map(\.day) == ["2026-10-03", "2026-10-02", "2026-09-30"].map { PartialDate(tag: $0) })
        #expect(days.map { $0.plays.map(\.id) } == [[5], [4, 3, 2], [1]])
        #expect(plays.days(in: .gmt).map(\.plays.count) == [3, 1, 1])
        #expect([Play]().days(in: .gmt).isEmpty)
    }
}
