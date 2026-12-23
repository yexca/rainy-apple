import Foundation
import RainyModel

/// The plays of one day.
public struct HistoryDay: Identifiable, Sendable {
    public let day: PartialDate
    /// The latest one first.
    public let plays: ArraySlice<Play>
    public var id: PartialDate { day }
}

extension [Play] {
    /// Puts the plays, of which the latest is the first, into days.
    func days(in timeZone: TimeZone) -> [HistoryDay] {
        let calendar = Calendar.gregorian(in: timeZone)
        var days: [HistoryDay] = []
        var start = 0
        while start < count {
            let moment = self[start].playedAt ?? .distantPast
            let morning = calendar.startOfDay(for: moment)
            // A play without a time stays with the one before it.
            let end = self[start...].firstIndex { play in play.playedAt.map { $0 < morning } ?? false } ?? count
            days.append(HistoryDay(day: PartialDate(of: moment, in: timeZone), plays: self[start..<end]))
            start = end
        }
        return days
    }
}
