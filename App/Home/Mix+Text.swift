import Foundation
import RainyScreens

extension Mix.Kind {
    var title: LocalizedStringResource {
        switch self {
        case .daily: "Daily Mix"
        case .weekly: "Weekly Mix"
        }
    }

    var playTitle: LocalizedStringResource {
        switch self {
        case .daily: "Play Daily Mix"
        case .weekly: "Play Weekly Mix"
        }
    }
}

extension Mix {
    /// `Friday, October 2`, or `Sep 28 – Oct 4`; nil when the server did not tell.
    var periodText: String? {
        let style = Date.FormatStyle(timeZone: .gmt)
        return kind == .daily ? start?.start.formatted(style.weekday(.wide).month(.wide).day()) : weekText
    }

    /// `Fri, Oct 2`, or `Sep 28 – Oct 4`.
    var shortPeriodText: String? {
        let style = Date.FormatStyle(timeZone: .gmt)
        return kind == .daily ? start?.start.formatted(style.weekday(.abbreviated).month(.abbreviated).day()) : weekText
    }

    private var weekText: String? {
        guard let start, let end else { return nil }
        return (start.start..<end.start).formatted(Date.IntervalFormatStyle(timeZone: .gmt).month(.abbreviated).day())
    }
}
