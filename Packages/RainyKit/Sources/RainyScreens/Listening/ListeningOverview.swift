import Foundation
import RainyModel

/// A listening report with what follows from it.
public struct ListeningOverview: Sendable {
    /// A bar of the chart.
    public struct Interval: Identifiable, Hashable, Sendable {
        public let start: Date
        public let plays: Int
        public let duration: TimeInterval
        public var id: Date { start }
    }

    public let period: ListeningPeriod
    public let report: ListeningReport
    public let totals: ListeningReport.Totals
    public let timeline: [Interval]
    public let clock: ListeningClock
    /// How many days it is about, also the ones without music.
    let dayCount: Int

    init(_ report: ListeningReport, of period: ListeningPeriod, in timeZone: TimeZone) {
        self.period = period
        self.report = report
        totals = report.totals ?? ListeningReport.Totals()
        timeline = report.timeline.compactMap { interval in
            interval.start.map { Interval(start: $0, plays: interval.plays, duration: interval.duration) }
        }
        clock = ListeningClock(report.clock)
        dayCount = if let from = report.from, let to = report.to, from < to {
            // The end is no part of the period any more.
            PartialDate(of: to - 0.001, in: timeZone).days(since: PartialDate(of: from, in: timeZone)) + 1
        } else {
            1
        }
    }

    public var isEmpty: Bool { totals.plays == 0 }

    public var playsPerDay: Double { Double(totals.plays) / Double(dayCount) }

    /// How much more than in the period of the same length before, as a fraction; nil without plays there.
    public var change: (plays: Double?, duration: Double?) {
        (
            Self.change(from: Double(report.previous?.plays ?? 0), to: Double(totals.plays)),
            Self.change(from: report.previous?.duration ?? 0, to: totals.duration)
        )
    }

    private static func change(from previous: Double, to current: Double) -> Double? {
        // Whole percents, so that a change that is written as 0 has no direction either.
        previous > 0 ? ((current - previous) / previous * 100).rounded() / 100 : nil
    }

    /// The bar a moment is in.
    public func interval(at moment: Date) -> Interval? { timeline.last { $0.start <= moment } ?? timeline.first }

    /// The most played songs that can still be played, in their order.
    private var playable: [Track] { report.topTracks.compactMap(\.playable) }

    /// Plays the most played songs from one of them.
    @MainActor
    public func play(_ entry: ListeningReport.TopEntry, with account: Account) {
        let songs = playable
        guard let chosen = entry.playable, let index = songs.firstIndex(where: { $0.id == chosen.id }) else { return }
        account.play(songs, from: index)
    }
}

extension ListeningReport.TopEntry {
    /// nil for a song that is gone.
    public var playable: Track? { track.flatMap { $0.missing ? nil : $0 } }
}

extension Play {
    /// nil for a song that is gone.
    public var playable: Track? { track.flatMap { $0.missing ? nil : $0 } }
}
