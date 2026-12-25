import Foundation
import Observation
import RainyAPI
import RainyModel

/// The home page. `Navigator` keeps it as long as the window is open, because the views of the page come and go, and
/// the server picks other songs each time it is asked.
@MainActor @Observable
public final class HomeModel {
    private struct MixVersion: Hashable {
        var account: Account.Version
        var start: PartialDate
        var timeZone: TimeZone
        var tries: Int
    }

    private struct RecapVersion: Hashable {
        var account: Account.Version
        var month: CalendarMonth
        var timeZone: TimeZone
    }

    /// The albums.
    public let shelves = Loader<Home>()
    public let picks = Loader<SongPicks>()
    private let mixes = Dictionary(uniqueKeysWithValues: Mix.Kind.allCases.map { ($0, Loader<Mix>()) })

    private let recaps = Loader<MonthRecap>()

    /// The day of the last look at the clock.
    private var today: Today?
    /// Goes up when the server still answered with the mix from before.
    @ObservationIgnored private var mixTries = 0

    /// The kind of picks the listener chose. `pickKind` is the one there is.
    private var chosenKind = PickKind.quick
    /// The visit the picks were last looked at for, and when they were picked.
    @ObservationIgnored private var visit: Int?
    @ObservationIgnored private var pickedAt = Date.distantPast

    /// How long the same picks are there when the listener comes back to the page.
    static let picksLast: TimeInterval = 30 * 60
    /// How long to wait for a mix or a recap that should be there already.
    static let retryDelay: TimeInterval = 5 * 60

    public init() {}

    public func loadShelves(from account: Account) async {
        await shelves.update(to: account.version, keeping: .home(), from: account)
    }

    /// Other random albums, which the server otherwise keeps for a while.
    public func reshuffle(from account: Account) async {
        await shelves.reload { () async throws(APIError) in
            try await account.send(.home(reshuffle: true), keptAs: .home())
        }
    }

    /// Asks for everything again, as the listener wants. That also picks other songs.
    public func reload(at now: Date, from account: Account) async {
        async let shelves: Void = shelves.reload()
        async let daily: Void = mix(.daily).reload()
        async let weekly: Void = mix(.weekly).reload()
        async let recap: Void = recaps.reload()
        async let picks: Void = picks.reload(pick(at: now, from: account))
        _ = await (shelves, daily, weekly, recap, picks)
    }

    // MARK: The mixes

    public func mix(_ kind: Mix.Kind) -> Loader<Mix> { mixes[kind]! }

    /// The mix, where the home page has something to show: one with songs, and not one from before when the next one
    /// could not be loaded, or is not there yet after the start of the app.
    public func suggestion(_ kind: Mix.Kind) -> Mix? {
        let loader = mix(kind)
        guard let mix = loader.value, !mix.tracks.isEmpty else { return nil }
        if loader.error != nil || loader.isFromLastTime, let start = mix.start, let today,
           start < today.start(of: kind) { return nil }
        return mix
    }

    /// Loads the mixes of this moment.
    /// - Returns: When to ask again.
    public func loadMixes(at now: Date, in timeZone: TimeZone, from account: Account) async -> Date {
        let today = Today(at: now, in: timeZone)
        self.today = today
        async let daily = load(.daily, of: today, from: account)
        async let weekly = load(.weekly, of: today, from: account)
        let areCurrent = await (daily, weekly) == (true, true)
        return areCurrent ? today.end : min(today.end, now + Self.retryDelay)
    }

    /// - Returns: Whether it is there. The server's clock may be behind this one, so that it answers with the mix from
    ///   before.
    private func load(_ kind: Mix.Kind, of today: Today, from account: Account) async -> Bool {
        let loader = mix(kind)
        let start = today.start(of: kind)
        let version = MixVersion(
            account: account.version, start: start, timeZone: today.timeZone, tries: mixTries
        )
        await account.update(loader, to: version, with: kind, in: today.timeZone)
        guard let mix = loader.value, loader.error == nil, !loader.isFromLastTime else { return false }
        guard let answered = mix.start, answered < start else { return true }
        // The next try asks again, although there was an answer.
        mixTries += 1
        return false
    }

    // MARK: The month before

    /// The recap of the month before, in the first week of a month and only when something was played.
    public var recap: MonthRecap? {
        guard let recap = recaps.value, recap.plays > 0, recap.month == today?.monthToRecap else { return nil }
        return recap
    }

    /// Loads the recap of this moment, if there is one.
    /// - Returns: When to ask again.
    public func loadRecap(at now: Date, in timeZone: TimeZone, from account: Account) async -> Date {
        let today = Today(at: now, in: timeZone)
        self.today = today
        guard let month = today.monthToRecap else { return today.end }
        let version = RecapVersion(account: account.version, month: month, timeZone: timeZone)
        await recaps.update(to: version) { () async throws(APIError) in
            let bounds = ListeningPeriod.month(month).bounds(on: today)
            let request = Endpoint.listeningReport(from: bounds.from, to: bounds.to, timeZone: timeZone, limit: 1)
            return MonthRecap(try await account.send(request), of: month)
        }
        return recaps.error == nil ? today.end : min(today.end, now + Self.retryDelay)
    }

    // MARK: Picked songs

    /// The kinds that have songs.
    public var pickKinds: [PickKind] {
        PickKind.allCases.filter { picks.value?.tracks($0).isEmpty == false }
    }

    /// The kind on the screen; nil when nothing was picked.
    public var pickKind: PickKind? {
        get { pickKinds.contains(chosenKind) ? chosenKind : pickKinds.first }
        set { if let newValue { chosenKind = newValue } }
    }

    /// Why a song was picked, as far as this version knows the reason.
    public func reason(for track: Track) -> PickReason? { picks.value?.reasons?[track.id].flatMap(PickReason.init) }

    /// Picks songs when the listener comes to the page. Nothing else that happens there picks others.
    /// - Parameter visit: Another number each time the listener comes.
    public func loadPicks(for visit: Int, at now: Date, from account: Account) async {
        let isNew = visit != self.visit
        self.visit = visit
        if picks.value != nil {
            let areOld = pickKinds.isEmpty || now.timeIntervalSince(pickedAt) >= Self.picksLast
            guard isNew, areOld else { return }
        }
        await picks.update(to: visit, pick(at: now, from: account))
    }

    /// Picks other songs, as the listener wants.
    public func pickOthers(at now: Date, from account: Account) async {
        await picks.reload(pick(at: now, from: account))
        if let error = picks.error { account.say(.failed(error)) }
    }

    private func pick(at now: Date, from account: Account) -> Loader<SongPicks>.Request {
        { [weak self] () async throws(APIError) in
            let picks = try await account.send(.songPicks)
            self?.pickedAt = now
            return picks
        }
    }
}
