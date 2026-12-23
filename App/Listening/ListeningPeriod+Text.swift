import Foundation
import RainyScreens

extension ListeningPeriod {
    /// `30 days`, `October 2026`, or `2026`.
    var title: String {
        switch self {
        case .days(let count): String(localized: "\(count) days")
        case .months(let count): String(localized: "\(count) months")
        case .allTime: String(localized: "All")
        case .month(let month): month.date.monthText(withYear: true)
        case .year(let year): CalendarMonth(year: year, month: 1).date.yearText
        }
    }

    /// For a period that has others of its kind next to it.
    var neighborTitles: (previous: LocalizedStringResource, next: LocalizedStringResource)? {
        switch self {
        case .days, .months, .allTime: nil
        case .month: ("Previous Month", "Next Month")
        case .year: ("Previous Year", "Next Year")
        }
    }
}

extension ClosedRange<PartialDate> {
    /// `Nov 25 – Dec 24`, with the years where one of them is another one than now.
    func text(on today: PartialDate?) -> String {
        let style = Date.IntervalFormatStyle(timeZone: .gmt).month(.abbreviated).day()
        return (lowerBound.start..<upperBound.start)
            .formatted(lowerBound.year == today?.year ? style : style.year())
    }
}
