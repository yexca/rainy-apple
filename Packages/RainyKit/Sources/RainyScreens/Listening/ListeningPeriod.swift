import Foundation

/// The time a listening report is about. Its days are the ones where the listener is.
public enum ListeningPeriod: Hashable, Sendable {
    /// Today and the days before it.
    case days(Int)
    /// This month and the ones before it.
    case months(Int)
    case allTime
    case month(CalendarMonth)
    case year(Int)

    /// The ones that end now.
    public static let recent: [Self] = [.days(7), .days(30), .days(90), .months(12), .allTime]

    /// What the server is asked for.
    struct Bounds: Hashable, Sendable {
        /// nil for the first play.
        var from: Date?
        /// nil for now. It is not a part of the period.
        var to: Date?
    }

    /// The first day, and the one after the last. nil where the first play or this moment is the limit.
    private func days(on today: Today) -> (first: PartialDate?, end: PartialDate?) {
        switch self {
        case .days(let count): (today.day.adding(days: 1 - count), nil)
        case .months(let count): (today.month.adding(1 - count).date, nil)
        case .allTime: (nil, nil)
        case .month(let month): (month.date, month.adding(1).date)
        case .year(let year): (CalendarMonth(year: year, month: 1).date, CalendarMonth(year: year + 1, month: 1).date)
        }
    }

    func bounds(on today: Today) -> Bounds {
        let days = days(on: today)
        return Bounds(from: days.first?.midnight(in: today.timeZone), to: days.end?.midnight(in: today.timeZone))
    }

    /// The days of a period whose name does not tell them; nil for a month or year, and before the first play.
    func covered(on today: Today, since firstPlay: Date?) -> ClosedRange<PartialDate>? {
        let days = days(on: today)
        guard days.end == nil,
              let first = days.first ?? firstPlay.map({ PartialDate(of: $0, in: today.timeZone) }) else { return nil }
        return min(first, today.day)...today.day
    }
}

/// The months the listener can ask for: from the one of the first play to this one.
public struct ListeningSpan: Hashable, Sendable {
    private let months: ClosedRange<CalendarMonth>

    /// - Parameter firstPlay: nil when there is none, or nobody knows it yet.
    init(since firstPlay: Date?, on today: Today) {
        let first = firstPlay.map { CalendarMonth(of: $0, in: today.timeZone) } ?? today.month
        months = min(first, today.month)...today.month
    }

    /// The latest one first.
    public var years: [Int] { (months.lowerBound.year...months.upperBound.year).reversed() }

    public func contains(_ period: ListeningPeriod) -> Bool {
        switch period {
        case .month(let month): months.contains(month)
        case .year(let year): years.contains(year)
        case .days, .months, .allTime: true
        }
    }

    /// The month or year before or after this one, where the listener can ask for it. Other periods have none.
    public func neighbor(of period: ListeningPeriod, _ offset: Int) -> ListeningPeriod? {
        let neighbor: ListeningPeriod
        switch period {
        case .month(let month): neighbor = .month(month.adding(offset))
        case .year(let year): neighbor = .year(year + offset)
        case .days, .months, .allTime: return nil
        }
        return contains(neighbor) ? neighbor : nil
    }
}
