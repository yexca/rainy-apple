import Foundation
import LoopbackServer
import RainyAPI
import Synchronization
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyScreens

@MainActor
final class ListeningModelTests {
    /// What the server knows.
    private struct Offer {
        /// Every play is one of the same song.
        var plays: [Int64] = []
        var isDown = false
        /// Reports from this time on wait until the test lets them go.
        var held: Int64?
    }

    private final class Offered: Sendable { let now = Mutex(Offer()) }

    private let rainy: FakeRainy
    private let account: Account
    private let model = ListeningModel()
    private let directory = URL.forOneTest
    private let offer: Offered

    private static let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    /// Eight o'clock on a Friday evening in Tokyo, and the midnight after it.
    private let friday = Date(timeIntervalSince1970: 1_790_938_800)
    private let midnight = Date(timeIntervalSince1970: 1_790_953_200)
    private let september = ListeningPeriod.month(CalendarMonth(year: 2026, month: 9))
    private let august = ListeningPeriod.month(CalendarMonth(year: 2026, month: 8))

    init() async throws {
        let offer = Offered()
        self.offer = offer
        rainy = try await FakeRainy()
        account = try await .signedIn(to: rainy, directory: directory)
        rainy.change { $0.intercept = { try await Self.answer($0, $1, offer) } }
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    private static func answer(
        _ request: LoopbackServer.Request, _ reply: LoopbackServer.Reply, _ offer: Offered
    ) async throws -> Bool {
        guard request.path.hasPrefix("/api/listening/") else { return false }
        let from = Int64(request.query["from"] ?? "") ?? 0
        let to = Int64(request.query["to"] ?? "") ?? .max
        while offer.now.withLock({ $0.held == from }) { try await Task.sleep(for: .milliseconds(5)) }
        let now = offer.now.withLock { $0 }
        let plays = now.plays.filter { (from..<to).contains($0) }.sorted(by: >)
        if now.isDown {
            try await reply.send(500)
        } else if request.path.hasSuffix("report") {
            let first = now.plays.min() ?? 0
            try await reply.send(json: #"{"firstPlayAt": \#(first), "totals": {"plays": \#(plays.count)}}"#)
        } else {
            let offset = Int(request.query["offset"] ?? "") ?? 0
            let limit = min(500, Int(request.query["limit"] ?? "") ?? 50)
            let page = plays.dropFirst(offset).prefix(limit).map {
                #"{"id": \#($0), "trackId": "t1", "title": "Song 1", "playedAt": \#($0)}"#
            }
            try await reply.send(json: #"{"items": [\#(page.joined(separator: ","))], "total": \#(plays.count)}"#)
        }
        return true
    }

    private func change(_ change: @Sendable (inout Offer) -> Void) { offer.now.withLock { change(&$0) } }
    private func play(_ times: [Date]) {
        let times = times.map(\.millisecondsSince1970)
        change { $0.plays += times }
    }
    @discardableResult
    private func load(at now: Date? = nil) async -> Date {
        await model.load(at: now ?? friday, in: Self.tokyo, from: account)
    }
    private var reports: Int { rainy.count("GET /api/listening/report") }
    private var plays: Int? { model.report.value?.totals.plays }

    @Test func itBeginsWithTheLast30Days() async {
        play([friday - 60, friday - 29 * 86_400, friday - 30 * 86_400])
        #expect(await load() == midnight)
        #expect(model.period == .days(30))
        #expect(plays == 2)
        #expect(rainy.server.requests.last?.query["tz"] == "Asia/Tokyo")
        #expect(rainy.server.requests.last?.query["to"] == nil)
        #expect(rainy.count("GET /api/listening/history") == 0, "Nobody looks at it")
        #expect(model.days?.lowerBound == PartialDate(tag: "2026-09-03"))
        #expect(model.span?.years == [2026])
        #expect(model.hasNeverPlayed == false)
    }

    @Test func anOldReportIsKnownAsOne() async {
        play([friday - 60, friday - 20 * 86_400])
        await load()
        model.period = september
        #expect(model.isOutdated)
        #expect(plays == 2, "It stays until the next one is there")
        await load()
        #expect(!model.isOutdated)
        #expect(plays == 1)
        model.period = .days(30)
        #expect(model.isOutdated)
        await load()
        #expect(plays == 2)
    }

    @Test func aLateAnswerDoesNotReplaceALaterChoice() async throws {
        play([friday - 60, friday - 20 * 86_400, friday - 40 * 86_400, friday - 41 * 86_400, friday - 42 * 86_400])
        await load()
        let held = august.bounds(on: Today(at: friday, in: Self.tokyo)).from?.millisecondsSince1970
        change { $0.held = held }
        model.period = august
        let late = Task { await load() }
        try await until { reports == 2 }
        model.period = september
        await load()
        #expect(plays == 1)
        change { $0.held = nil }
        _ = await late.value
        #expect(model.report.value?.period == september)
        #expect(plays == 1)
        #expect(!model.isOutdated)
    }

    @Test func aPeriodThatCannotBeLoadedIsNotShownAsAnother() async {
        play([friday - 60])
        await load()
        change { $0.isDown = true }
        await model.reload()
        #expect(model.failure == nil, "The report of this period stays")
        #expect(model.report.error != nil)
        model.period = september
        await load()
        #expect(model.failure != nil)
        model.period = .days(30)
        await load()
        #expect(model.failure == nil)
        #expect(plays == 1)

        model.period = september
        change { $0.isDown = false }
        await load()
        #expect(model.failure == nil)
        #expect(plays == 0)
    }

    @Test func aNewDayMovesTheLastDays() async {
        play([friday - 60, friday - 29 * 86_400])
        await load()
        #expect(await load(at: friday + 60) == midnight)
        #expect(reports == 1)
        #expect(await load(at: midnight) == midnight + 86_400)
        #expect(plays == 1)
        #expect(!model.isOutdated)

        model.period = august
        await load(at: midnight)
        await load(at: midnight + 86_400)
        #expect(reports == 3, "A month that is over stays the same")
    }

    @Test func onlyAPlayTheServerTookChangesTheReport() async {
        account.session.enterForeground()
        await load()
        let version = model.version(for: account)
        account.session.note(.position)
        #expect(model.version(for: account) == version)
        account.session.note(.play)
        #expect(model.version(for: account) != version)
        play([friday - 60])
        await load()
        #expect(reports == 2)
        #expect(plays == 1)
        #expect(!model.isOutdated)
    }

    @Test func whoNeverPlayedAnythingIsTold() async {
        #expect(model.hasNeverPlayed == nil)
        await load()
        #expect(model.report.value?.isEmpty == true)
        #expect(model.hasNeverPlayed == true)
        #expect(model.span?.contains(august) == false)
        play([friday - 40 * 86_400])
        await model.reload()
        #expect(model.report.value?.isEmpty == true)
        #expect(model.hasNeverPlayed == false)
        #expect(model.span?.contains(august) == true)
    }

    // MARK: The history

    @Test func theHistoryIsLoadedPageByPage() async throws {
        play((0..<620).map { friday - 60 - Double($0) * 300 })
        model.column = .history
        await load()
        #expect(model.history.items.count == 100)
        #expect(model.historyDays.map(\.day) == [PartialDate(tag: "2026-10-02")])
        while model.history.hasMore { await model.history.loadMore() }
        #expect(model.history.items.count == 620)
        #expect(model.historyDays.map { model.age(of: $0.day) } == [0, 1, 2])

        // A new play puts itself on top, and the list stays as long as it was. One answer has 500 plays at most.
        play([friday + 60])
        account.session.enterForeground()
        account.session.note(.play)
        await load(at: friday + 120)
        #expect(model.history.items.count == 620)
        #expect(model.history.items.first?.playedAt == friday + 60)
        #expect(model.history.hasMore)
    }

    @Test func theHistoryFollowsThePeriod() async {
        play([friday - 60, friday - 20 * 86_400, friday - 40 * 86_400])
        await load()
        model.column = .history
        #expect(!model.isOutdated)
        await load()
        #expect(reports == 1)
        #expect(model.history.items.count == 2)
        model.period = august
        #expect(model.isOutdated)
        await load()
        #expect(!model.isOutdated)
        #expect(model.history.items.count == 1)

        change { $0.isDown = true }
        model.period = september
        await load()
        #expect(model.failure != nil)
    }
}
