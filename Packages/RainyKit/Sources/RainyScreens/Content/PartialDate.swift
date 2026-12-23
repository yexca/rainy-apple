import Foundation

/// A day, or only its month or year where nobody tells more.
public struct PartialDate: Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int?
    /// nil without a month.
    public let day: Int?

    /// Its first moment in UTC, for a text that is formatted in UTC, too.
    public let start: Date

    private static let gregorian = Calendar.gregorian(in: .gmt)

    /// nil when there is no such day.
    public init?(year: Int, month: Int? = nil, day: Int? = nil) {
        let parts = DateComponents(calendar: Self.gregorian, year: year, month: month ?? 1, day: day ?? 1)
        guard (1000...2999).contains(year), parts.isValidDate, let start = parts.date else { return nil }
        (self.year, self.month, self.day, self.start) = (year, month, day, start)
    }

    /// Reads a date tag in the forms the server knows: `2023`, `2023-05`, `2023.5.4`, `2023/05/04`, with a time after
    /// the day, `20230504`, and `2023年5月4日`.
    public init?(tag: String) {
        let tag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        let numbers = tag.split { !$0.isDigit }
        let marks = tag.split(whereSeparator: \.isDigit)
        guard tag.first?.isDigit == true, let first = numbers.first else { return nil }
        if first.count == 8, numbers.count == 1, marks.isEmpty {
            self.init([first.prefix(4), first.dropFirst(4).prefix(2), first.suffix(2)])
            return
        }
        guard first.count == 4 else { return nil }
        switch marks {
        case [], ["年"]: self.init([first])
        case ["-"], ["."], ["/"], ["年", "月"]: self.init(Array(numbers))
        case ["-", "-"], [".", "."], ["/", "/"], ["年", "月", "日"]: self.init(Array(numbers))
        default:
            // The time of day says nothing here.
            guard marks.count > 3, marks[0] == marks[1], ["-", ".", "/"].contains(marks[0]),
                  ["T", " "].contains(marks[2]), marks[3] == ":" else { return nil }
            self.init(Array(numbers.prefix(3)))
        }
    }

    private init?(_ parts: [Substring]) {
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count, parts.dropFirst().allSatisfy({ $0.count <= 2 }) else { return nil }
        self.init(
            year: numbers[0], month: numbers.count > 1 ? numbers[1] : nil, day: numbers.count > 2 ? numbers[2] : nil
        )
    }

    /// The day a moment belongs to.
    init(of moment: Date, in timeZone: TimeZone) {
        let day = Calendar.gregorian(in: timeZone).dateComponents([.year, .month, .day], from: moment)
        // A calendar always has these parts.
        self = PartialDate(year: day.year ?? 0, month: day.month, day: day.day) ?? PartialDate(start: .distantPast)
    }

    init(firstOf month: CalendarMonth) {
        self = PartialDate(year: month.year, month: month.month, day: 1) ?? PartialDate(start: .distantPast)
    }

    private init(start: Date) {
        let parts = Self.gregorian.dateComponents([.year, .month, .day], from: start)
        (year, month, day, self.start) = (parts.year ?? 0, parts.month, parts.day, start)
    }

    func adding(days: Int) -> PartialDate { PartialDate(start: start + TimeInterval(days) * 86_400) }

    /// How many days after another one it is.
    func days(since other: PartialDate) -> Int { Int((start.timeIntervalSince(other.start) / 86_400).rounded()) }

    /// When it begins for the listener, which is at midnight unless a clock change leaves that out.
    func midnight(in timeZone: TimeZone) -> Date {
        let calendar = Calendar.gregorian(in: timeZone)
        let parts = DateComponents(year: year, month: month ?? 1, day: day ?? 1)
        return calendar.date(from: parts).map(calendar.startOfDay) ?? start
    }

    /// A month or a year alone comes before the days in it.
    public static func < (one: Self, other: Self) -> Bool {
        (one.year, one.month ?? 0, one.day ?? 0) < (other.year, other.month ?? 0, other.day ?? 0)
    }
}

extension Calendar {
    /// The calendar of the server and of tags, whichever the listener prefers to read.
    static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

private extension Character {
    var isDigit: Bool { isASCII && isNumber }
}
