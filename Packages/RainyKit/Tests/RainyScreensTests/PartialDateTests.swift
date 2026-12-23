import Foundation
import Testing
@testable import RainyScreens

struct PartialDateTests {
    @Test(arguments: [
        ("2023", 2023, nil, nil),
        (" 2023-05 ", 2023, 5, nil),
        ("2023-05-04", 2023, 5, 4),
        ("2023.5.4", 2023, 5, 4),
        ("2023/05/04", 2023, 5, 4),
        ("20230504", 2023, 5, 4),
        ("2023-05-04T21:30:00Z", 2023, 5, 4),
        ("2023-05-04 21:30", 2023, 5, 4),
        ("2023年", 2023, nil, nil),
        ("2023年5月", 2023, 5, nil),
        ("2023年5月4日", 2023, 5, 4),
    ])
    func readsTheFormsTheServerKnows(tag: String, year: Int, month: Int?, day: Int?) throws {
        let date = try #require(PartialDate(tag: tag))
        #expect((date.year, date.month, date.day) == (year, month, day))
    }

    @Test(arguments: [
        "", "May 2023", "23-05-04", "2023-13", "2023-02-30", "2023-05-004", "2023-05/04", "2023-05-04-06", "0000",
        "202305", "2023月5年",
    ])
    func saysNothingWhereThereIsNoDate(tag: String) {
        #expect(PartialDate(tag: tag) == nil)
    }

    @Test func aYearOrAMonthAloneComesBeforeTheDaysInIt() throws {
        let tags = ["2022-12-31", "2023", "2023-01", "2023-01-01", "2023-01-02", "2023-02", "2024"]
        let dates = try tags.map { try #require(PartialDate(tag: $0)) }
        #expect(dates.reversed().sorted() == dates)
    }

    @Test func aDateIsTheSameDayInEveryTimeZone() throws {
        let date = try #require(PartialDate(tag: "2023-05-04"))
        #expect(date.start == Date(timeIntervalSince1970: 1_683_158_400))
    }
}
