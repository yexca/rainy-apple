import Foundation

/// A month of one year.
public struct CalendarMonth: Hashable, Comparable, Sendable {
    /// Months since January of the year 0.
    private let index: Int

    public var year: Int { index / 12 }
    /// From 1 to 12.
    public var month: Int { index % 12 + 1 }
    public var date: PartialDate { PartialDate(firstOf: self) }

    public init(year: Int, month: Int) { index = year * 12 + month - 1 }

    init(of moment: Date, in timeZone: TimeZone) {
        let parts = Calendar.gregorian(in: timeZone).dateComponents([.year, .month], from: moment)
        self.init(year: parts.year ?? 0, month: parts.month ?? 1)
    }

    private init(index: Int) { self.index = index }

    func adding(_ months: Int) -> CalendarMonth { CalendarMonth(index: index + months) }

    public static func < (one: Self, other: Self) -> Bool { one.index < other.index }
}
