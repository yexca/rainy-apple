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
final class HomeModelTests {
    /// What the server answers next.
    private struct Offer {
        var day = "2026-10-02"
        var week = "2026-09-28"
        var mixTracks = ["m1", "m2"]
        var picks = #"{"quick": [{"id": "q1"}, {"id": "q2"}], "onRepeat": [{"id": "r1"}]}"#
        var recap = #"{"totals": {"plays": 12, "duration": 3600}, "topArtists": [{"name": "Rain"}]}"#
        var isDown = false
        var picksTaken = 0
    }

    private let rainy: FakeRainy
    private let account: Account
    private let model = HomeModel()
    private let directory = URL.forOneTest
    private let offer: Offered

    /// The server's side holds on to it, too.
    private final class Offered: Sendable { let now = Mutex(Offer()) }

    private static let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    /// Eight o'clock on a Friday evening in Tokyo, and the midnight after it.
    private let friday = Date(timeIntervalSince1970: 1_790_938_800)
    private let midnight = Date(timeIntervalSince1970: 1_790_953_200)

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
        let paths = ["/api/recommend/", "/api/home", "/api/listening/report"]
        guard paths.contains(where: request.path.hasPrefix) else { return false }
        let now = offer.now.withLock {
            if request.path.hasSuffix("picks") { $0.picksTaken += 1 }
            return $0
        }
        let tracks = now.mixTracks.map { #"{"id": "\#($0)"}"# }.joined(separator: ",")
        switch request.path {
        case _ where now.isDown: try await reply.send(500)
        case "/api/recommend/daily": try await reply.send(json: #"{"date": "\#(now.day)", "tracks": [\#(tracks)]}"#)
        case "/api/recommend/weekly": try await reply.send(json: #"{"week": "\#(now.week)", "tracks": [\#(tracks)]}"#)
        case "/api/recommend/picks": try await reply.send(json: now.picks)
        case "/api/listening/report": try await reply.send(json: now.recap)
        default: try await reply.send(json: "{}")
        }
        return true
    }

    private func change(_ change: @Sendable (inout Offer) -> Void) { offer.now.withLock { change(&$0) } }
    private var picksTaken: Int { offer.now.withLock { $0.picksTaken } }
    private func loadMixes(at now: Date) async -> Date {
        await model.loadMixes(at: now, in: Self.tokyo, from: account)
    }

    // MARK: The mixes

    @Test func theNextDayBringsAnotherMix() async throws {
        #expect(await loadMixes(at: friday) == midnight)
        #expect(model.suggestion(.daily)?.start == PartialDate(tag: "2026-10-02"))
        #expect(model.suggestion(.weekly)?.start == PartialDate(tag: "2026-09-28"))
        #expect(rainy.server.requests.allSatisfy { !$0.path.contains("recommend") || $0.query["tz"] == "Asia/Tokyo" })

        #expect(await loadMixes(at: friday + 60) == midnight)
        #expect(rainy.count("GET /api/recommend/daily") == 1, "It is the same all day")

        change { $0.day = "2026-10-03" }
        #expect(await loadMixes(at: midnight) == midnight + 86_400)
        #expect(model.suggestion(.daily)?.start == PartialDate(tag: "2026-10-03"))
        #expect(rainy.count("GET /api/recommend/daily") == 2)
        #expect(rainy.count("GET /api/recommend/weekly") == 1, "The week goes on")

        change { ($0.day, $0.week) = ("2026-10-05", "2026-10-05") }
        _ = await loadMixes(at: midnight + 2 * 86_400)
        #expect(model.suggestion(.weekly)?.start == PartialDate(tag: "2026-10-05"))
    }

    @Test func aServerWhoseClockIsBehindIsAskedAgain() async {
        _ = await loadMixes(at: friday)
        let next = await loadMixes(at: midnight)
        #expect(next == midnight + HomeModel.retryDelay)
        #expect(model.suggestion(.daily)?.start == PartialDate(tag: "2026-10-02"), "It is what the server has")
        change { $0.day = "2026-10-03" }
        #expect(await loadMixes(at: next) == midnight + 86_400)
        #expect(model.suggestion(.daily)?.start == PartialDate(tag: "2026-10-03"))
    }

    @Test func aMixThatCannotBeLoadedIsNotSuggested() async {
        change { $0.isDown = true }
        #expect(await loadMixes(at: friday) == friday + HomeModel.retryDelay)
        #expect(model.suggestion(.daily) == nil)
        change { $0.isDown = false }
        _ = await loadMixes(at: friday)
        #expect(model.suggestion(.daily) != nil)

        // The next day, the one from before is no suggestion any more. The week is still the same.
        change { $0.isDown = true }
        _ = await loadMixes(at: midnight)
        #expect(model.suggestion(.daily) == nil)
        #expect(model.suggestion(.weekly) != nil)
    }

    @Test func anEmptyMixIsNotSuggested() async {
        change { $0.mixTracks = [] }
        #expect(await loadMixes(at: friday) == midnight)
        #expect(model.mix(.daily).value != nil)
        #expect(model.suggestion(.daily) == nil)
        #expect(model.suggestion(.weekly) == nil)
    }

    // MARK: The month before

    @Test func theFirstWeekOffersTheMonthBefore() async throws {
        #expect(await model.loadRecap(at: friday, in: Self.tokyo, from: account) == midnight)
        let recap = try #require(model.recap)
        #expect(recap.month == CalendarMonth(year: 2026, month: 9))
        #expect(recap.artist == "Rain")
        let request = try #require(rainy.server.requests.last)
        #expect(request.query["from"] == "1788188400000", "Midnight in Tokyo")
        #expect(request.query["to"] == "1790780400000")
        _ = await model.loadRecap(at: midnight, in: Self.tokyo, from: account)
        #expect(rainy.count("GET /api/listening/report") == 1)

        // The eighth day begins, and with the next month the recap is another one.
        _ = await model.loadRecap(at: midnight + 5 * 86_400, in: Self.tokyo, from: account)
        #expect(model.recap == nil)
        _ = await model.loadRecap(at: friday + 31 * 86_400, in: Self.tokyo, from: account)
        #expect(model.recap?.month == CalendarMonth(year: 2026, month: 10))
        #expect(rainy.count("GET /api/listening/report") == 2)
    }

    @Test func aMonthWithoutPlaysHasNoRecap() async {
        change { $0.recap = "{}" }
        #expect(await model.loadRecap(at: friday, in: Self.tokyo, from: account) == midnight)
        #expect(model.recap == nil)
    }

    @Test func aRecapThatCannotBeLoadedDisturbsNothing() async {
        change { $0.isDown = true }
        #expect(await model.loadRecap(at: friday, in: Self.tokyo, from: account) == friday + HomeModel.retryDelay)
        #expect(model.recap == nil)
        #expect(account.notice == nil)
        change { $0.isDown = false }
        _ = await loadMixes(at: friday)
        #expect(model.suggestion(.daily) != nil)
        _ = await model.loadRecap(at: friday + HomeModel.retryDelay, in: Self.tokyo, from: account)
        #expect(model.recap != nil)
    }

    // MARK: Picked songs

    @Test func onlyComingToThePagePicksSongs() async throws {
        await model.loadPicks(for: 1, at: friday, from: account)
        #expect(picksTaken == 1)
        let picks = model.picks.value

        // The width changes, or the server announces something: the views ask again.
        account.session.enterForeground()
        try await until { rainy.listenerCount == 1 }
        let version = account.version
        rainy.announce("library", #"{"reason": "scan"}"#)
        try await until { account.version != version }
        await model.loadPicks(for: 1, at: friday + 86_400, from: account)
        #expect(picksTaken == 1)

        // Whoever is back soon finds the same songs.
        await model.loadPicks(for: 2, at: friday + HomeModel.picksLast - 1, from: account)
        #expect(picksTaken == 1)
        #expect(model.picks.value == picks)
        await model.loadPicks(for: 3, at: friday + HomeModel.picksLast, from: account)
        #expect(picksTaken == 2)
        await model.loadPicks(for: 4, at: friday + HomeModel.picksLast + 60, from: account)
        #expect(picksTaken == 2, "The new ones last as long")
    }

    @Test func theListenerCanAskForOthers() async {
        await model.loadPicks(for: 1, at: friday, from: account)
        change { $0.picks = #"{"quick": [{"id": "q3"}]}"# }
        await model.pickOthers(at: friday + 60, from: account)
        #expect(model.picks.value?.quick.map(\.id) == ["q3"])
        await model.loadPicks(for: 2, at: friday + HomeModel.picksLast + 30, from: account)
        #expect(picksTaken == 2)

        change { $0.isDown = true }
        await model.pickOthers(at: friday + 120, from: account)
        #expect(model.picks.value?.quick.map(\.id) == ["q3"], "The songs stay when there are no others")
        #expect(account.notice != nil)
    }

    @Test func pullingDownAsksForEverything() async {
        await model.loadShelves(from: account)
        _ = await loadMixes(at: friday)
        await model.loadPicks(for: 1, at: friday, from: account)
        await model.reload(at: friday + 60, from: account)
        for path in ["home", "recommend/daily", "recommend/weekly", "recommend/picks"] {
            #expect(rainy.count("GET /api/\(path)") == 2, "\(path)")
        }
    }

    @Test func picksThatFailedAreTriedAgainOnTheSameVisit() async {
        change { $0.isDown = true }
        await model.loadPicks(for: 1, at: friday, from: account)
        #expect(model.pickKind == nil)
        change { $0.isDown = false }
        await model.loadPicks(for: 1, at: friday, from: account)
        #expect(model.pickKind == .quick)
    }

    @Test func whereNothingWasPickedTheNextVisitAsksAgain() async {
        change { $0.picks = "{}" }
        await model.loadPicks(for: 1, at: friday, from: account)
        #expect(model.pickKinds.isEmpty)
        change { $0.picks = #"{"rediscover": [{"id": "d1"}]}"# }
        await model.loadPicks(for: 1, at: friday + 1, from: account)
        #expect(model.pickKinds.isEmpty)
        await model.loadPicks(for: 2, at: friday + 2, from: account)
        #expect(model.pickKinds == [.rediscover])
    }

    @Test func aKindWithoutSongsIsLeftOut() async {
        await model.loadPicks(for: 1, at: friday, from: account)
        #expect(model.pickKinds == [.quick, .onRepeat])
        #expect(model.pickKind == .quick)
        model.pickKind = .onRepeat
        #expect(model.pickKind == .onRepeat)

        change { $0.picks = #"{"tryNew": [{"id": "n1"}], "reasons": {"n1": {"kind": "newGenre", "name": "Jazz"}}}"# }
        await model.pickOthers(at: friday, from: account)
        #expect(model.pickKind == .tryNew)
        #expect(model.reason(for: Track(id: "n1")) == .newGenre("Jazz"))
        #expect(model.reason(for: Track(id: "q1")) == nil)

        // What the listener chose comes back with its songs.
        change { $0.picks = #"{"quick": [{"id": "q1"}], "onRepeat": [{"id": "r1"}]}"# }
        await model.pickOthers(at: friday, from: account)
        #expect(model.pickKind == .onRepeat)
    }
}
