import Foundation
import RainyModel

/// What the home page tells of the month before.
public struct MonthRecap: Equatable, Sendable {
    public let month: CalendarMonth
    public let plays: Int
    public let duration: TimeInterval
    /// The artist the listener heard most; nil when nobody is named.
    public let artist: String?
    /// The plays of each day.
    public let days: [Int]

    init(_ report: ListeningReport, of month: CalendarMonth) {
        self.month = month
        plays = report.totals?.plays ?? 0
        duration = report.totals?.duration ?? 0
        artist = report.topArtists.first.map(\.name).flatMap { $0.isEmpty ? nil : $0 }
        days = report.timeline.map(\.plays)
    }
}
