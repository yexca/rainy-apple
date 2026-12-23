import Foundation
import RainyScreens

extension PartialDate {
    /// `May 4`, or `May`; nil when only the year is known.
    var dayText: String? {
        guard month != nil else { return nil }
        let style = Date.FormatStyle(timeZone: .gmt).month(.abbreviated)
        return start.formatted(day == nil ? style : style.day())
    }
}
