/// Plays by the day of the week and the hour, where the listener is.
public struct ListeningClock: Hashable, Sendable {
    public struct Cell: Hashable, Sendable {
        /// From 0 for Monday to 6 for Sunday.
        public var weekday: Int
        /// From 0 to 23.
        public var hour: Int

        public init(weekday: Int, hour: Int) { (self.weekday, self.hour) = (weekday, hour) }
    }

    private let plays: [[Int]]
    private let most: Int

    init(_ clock: [[Int]]) {
        plays = (0..<7).map { day in
            let hours = clock.indices.contains(day) ? clock[day] : []
            return Array((hours + Array(repeating: 0, count: 24)).prefix(24))
        }
        most = plays.joined().max() ?? 0
    }

    public subscript(cell: Cell) -> Int { plays[cell.weekday][cell.hour] }

    /// How dark a cell is: 0 without plays, and up to 4 for the hour with the most. The root keeps hours with few plays
    /// apart where one has very many.
    public func level(of cell: Cell) -> Int {
        guard self[cell] > 0 else { return 0 }
        return Int(((Double(self[cell]) / Double(most)).squareRoot() * 4).rounded(.up))
    }

    /// The hour of the week with the most plays; the earlier one of two.
    public var peak: Cell? {
        guard most > 0 else { return nil }
        for (weekday, hours) in plays.enumerated() {
            if let hour = hours.firstIndex(of: most) { return Cell(weekday: weekday, hour: hour) }
        }
        return nil
    }

    /// The day of the week with the most plays, and the hour with the most on all days, which can be of another day.
    public var habit: Cell? {
        guard most > 0 else { return nil }
        let days = (0..<7).map(total)
        let hours = (0..<24).map { hour in plays.reduce(0) { $0 + $1[hour] } }
        return Cell(weekday: days.firstIndex(of: days.max()!)!, hour: hours.firstIndex(of: hours.max()!)!)
    }

    public func total(on weekday: Int) -> Int { plays[weekday].reduce(0, +) }

    /// The hour with the most plays of a day; nil without one.
    public func peakHour(on weekday: Int) -> Int? {
        guard let most = plays[weekday].max(), most > 0 else { return nil }
        return plays[weekday].firstIndex(of: most)
    }

    /// The days in the order of the listener's calendar.
    /// - Parameter firstWeekday: As a calendar counts, where 1 is Sunday.
    public static func weekdays(startingOn firstWeekday: Int) -> [Int] { (0..<7).map { (firstWeekday + 5 + $0) % 7 } }
}
