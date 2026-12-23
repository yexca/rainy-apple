import Foundation
import Observation
import RainyAPI
import RainyModel

/// The listening report and the history of one period. `Navigator` keeps it while the page is open.
@MainActor @Observable
public final class ListeningModel {
    public enum Column: Hashable, Sendable { case overview, history }
    /// What the bars of the chart stand for.
    public enum Measure: Hashable, Sendable { case plays, hours }

    /// Changes when what was loaded before is out of date.
    public struct Version: Hashable, Sendable {
        var account: Account.Version
        /// The server counts a play once. How far the listener is in a song changes nothing.
        var plays: Int
        var period: ListeningPeriod
        var column: Column
    }

    private struct ContentVersion: Hashable {
        var account: Account.Version
        var plays: Int
        var bounds: ListeningPeriod.Bounds
        var timeZone: TimeZone
    }

    private struct ReportVersion: Hashable {
        var content: ContentVersion
        var period: ListeningPeriod
    }

    public var column = Column.overview
    public var measure = Measure.plays
    public var period: ListeningPeriod

    public let report = Loader<ListeningOverview>()
    public let history = PagedList<Play, ListeningPeriod>()
    public private(set) var today: Today?

    public init(_ period: ListeningPeriod = .days(30)) { self.period = period }

    public func version(for account: Account) -> Version {
        Version(account: account.version, plays: account.session.progress.plays, period: period, column: column)
    }

    /// Loads what the listener looks at. The report is always there, because it knows the first play.
    /// - Returns: When to ask again: the day is another one then.
    public func load(at now: Date, in timeZone: TimeZone, from account: Account) async -> Date {
        let today = Today(at: now, in: timeZone)
        self.today = today
        let bounds = period.bounds(on: today)
        let version = ContentVersion(
            account: account.version, plays: account.session.progress.plays, bounds: bounds, timeZone: timeZone
        )
        async let report: Void = loadReport(ReportVersion(content: version, period: period), from: account)
        if column == .history {
            await history.update(to: version, query: period) { _, offset, limit throws(APIError) in
                let request = Endpoint.listeningHistory(from: bounds.from, to: bounds.to, offset: offset, limit: limit)
                return try await account.send(request)
            }
        }
        await report
        return today.end
    }

    private func loadReport(_ version: ReportVersion, from account: Account) async {
        let (bounds, timeZone) = (version.content.bounds, version.content.timeZone)
        await report.update(to: version) { () async throws(APIError) in
            let report = try await account.send(.listeningReport(from: bounds.from, to: bounds.to, timeZone: timeZone))
            return ListeningOverview(report, of: version.period, in: timeZone)
        }
    }

    public func reload() async {
        async let report: Void = report.reload()
        if column == .history { await history.reload() }
        await report
    }

    // MARK: The period

    private var firstPlay: Date? { report.value?.report.firstPlayAt }

    /// The months and years to choose from.
    public var span: ListeningSpan? { today.map { ListeningSpan(since: firstPlay, on: $0) } }

    /// The days of the period, where its name does not tell them.
    public var days: ClosedRange<PartialDate>? { today.flatMap { period.covered(on: $0, since: firstPlay) } }

    /// Whether the listener never played anything; nil while nobody knows.
    public var hasNeverPlayed: Bool? { report.value.map { $0.report.firstPlayAt == nil } }

    // MARK: What is on the screen

    /// Whether the column still shows another period.
    public var isOutdated: Bool {
        switch column {
        case .overview: report.value.map { $0.period != period } ?? false
        case .history: history.query.map { $0 != period } ?? false
        }
    }

    /// Why there is nothing to show. An old period is not left standing for one that could not be loaded.
    public var failure: APIError? {
        switch column {
        case .overview: report.value == nil || isOutdated ? report.error : nil
        case .history: history.query == nil || isOutdated ? history.error : nil
        }
    }

    public var historyDays: [HistoryDay] { today.map { history.items.days(in: $0.timeZone) } ?? [] }

    /// How many days ago a day was.
    public func age(of day: PartialDate) -> Int? { today.map { $0.day.days(since: day) } }
}
