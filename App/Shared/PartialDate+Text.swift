import Foundation
import RainyScreens

extension PartialDate {
    /// `May 4`, or `May`; nil when only the year is known.
    var dayText: String? {
        guard month != nil else { return nil }
        let style = Date.FormatStyle(timeZone: .gmt).month(.abbreviated)
        return start.formatted(day == nil ? style : style.day())
    }

    /// `October`, or `October 2026`.
    func monthText(withYear: Bool) -> String {
        let style = Date.FormatStyle(timeZone: .gmt).month(.wide)
        return start.formatted(withYear ? style.year() : style)
    }

    /// `2026`, or `2026年`.
    var yearText: String { start.formatted(Date.FormatStyle(timeZone: .gmt).year()) }
}
