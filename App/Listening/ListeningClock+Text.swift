import Foundation
import RainyScreens

extension ListeningClock {
    /// `Monday`.
    static func name(of weekday: Int, isShort: Bool = false) -> String {
        let calendar = Calendar.current
        let names = isShort ? calendar.shortStandaloneWeekdaySymbols : calendar.standaloneWeekdaySymbols
        // They begin with Sunday.
        return names[(weekday + 1) % 7]
    }

    /// `9:00 PM`, or `21:00`.
    static func text(ofHour hour: Int) -> String {
        text(ofHour: hour, Date.FormatStyle(timeZone: .gmt).hour().minute())
    }

    /// `9 PM`, or `21`, which is only clear on a scale of hours.
    static func shortText(ofHour hour: Int) -> String { text(ofHour: hour, Date.FormatStyle(timeZone: .gmt).hour()) }

    private static func text(ofHour hour: Int, _ style: Date.FormatStyle) -> String {
        Date(timeIntervalSince1970: Double(hour) * 3600).formatted(style)
    }
}

extension ListeningClock.Cell {
    var weekdayText: String { ListeningClock.name(of: weekday) }
    var hourText: String { ListeningClock.text(ofHour: hour) }
}
