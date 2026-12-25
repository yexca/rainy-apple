import Foundation
import RainyAPI
import RainyModel

/// Songs the server picked for a day or a week.
public struct Mix: Equatable, Sendable {
    public enum Kind: Hashable, CaseIterable, Sendable { case daily, weekly }

    public let kind: Kind
    /// The day, or the Monday of the week; nil when the server's text is no date.
    public let start: PartialDate?
    public let tracks: [Track]

    init(_ mix: DailyMix) { (kind, start, tracks) = (.daily, PartialDate(tag: mix.date), mix.tracks) }
    init(_ mix: WeeklyMix) { (kind, start, tracks) = (.weekly, PartialDate(tag: mix.week), mix.tracks) }

    /// The last day it is for, which is a Sunday for a week.
    public var end: PartialDate? { kind == .daily ? start : start?.adding(days: 6) }

    /// The covers of its first albums, each once: four for a picture of several, or one.
    public var covers: [String] {
        var albums: Set<Album.ID?> = []
        let covers = tracks.filter { !$0.coverArt.isEmpty && albums.insert($0.albumId).inserted }.map(\.coverArt)
        return Array(covers.prefix(covers.count < 4 ? 1 : 4))
    }

    /// The artists in the order of the songs, each once.
    public var artists: [String] {
        var known: Set<String> = []
        let names = tracks.flatMap { $0.artists.isEmpty ? [$0.artist] : $0.artists.map(\.name) }
        return names.filter { !$0.isEmpty && known.insert($0).inserted }
    }
}

extension Account {
    /// Loads the mix, and shows the one from last time until it is there.
    func update(
        _ loader: Loader<Mix>, to version: some Hashable, with kind: Mix.Kind, in timeZone: TimeZone
    ) async {
        switch kind {
        case .daily: await loader.update(to: version, keeping: .dailyMix(timeZone: timeZone), from: self) { Mix($0) }
        case .weekly: await loader.update(to: version, keeping: .weeklyMix(timeZone: timeZone), from: self) { Mix($0) }
        }
    }
}
