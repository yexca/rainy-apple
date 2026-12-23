import RainyModel

/// The episodes of a show in the order they are listed, which is also the one they play in.
public struct Show: Equatable, Sendable {
    /// What came out in one year.
    public struct Year: Identifiable, Equatable, Sendable {
        /// nil for the episodes without a date, which come last.
        public let number: Int?
        public fileprivate(set) var episodes: [Track]

        public var id: Int? { number }
    }

    public let episodes: [Track]
    /// The years from the first to the last episode; empty when the episodes stand in the album's order, because
    /// nothing tells the month of any.
    public let years: [Year]
    private let dates: [Track.ID: PartialDate]

    /// `tracks` are in the album's order.
    public init(_ tracks: [Track]) {
        let dates = Dictionary(tracks.compactMap { track in track.day.map { (track.id, $0) } }) { first, _ in first }
        self.dates = dates
        guard dates.values.contains(where: { $0.month != nil }) else {
            (episodes, years) = (tracks, [])
            return
        }
        // Episodes of the same day stay in the album's order.
        let episodes = tracks.enumerated().sorted { one, other in
            switch (dates[one.element.id], dates[other.element.id]) {
            case (let date?, let otherDate?) where date != otherDate: date < otherDate
            case (_?, nil): true
            case (nil, _?): false
            default: one.offset < other.offset
            }
        }.map(\.element)
        self.episodes = episodes
        years = episodes.reduce(into: []) { years, episode in
            let number = dates[episode.id]?.year
            if years.last?.number != number || years.isEmpty { years.append(Year(number: number, episodes: [])) }
            years[years.count - 1].episodes.append(episode)
        }
    }

    public var isDated: Bool { !years.isEmpty }

    /// From the first to the last year, where the dates tell it.
    public var span: ClosedRange<Int>? {
        let numbers = years.compactMap(\.number)
        return numbers.first.flatMap { first in numbers.last.map { first...$0 } }
    }

    public var hasSeveralYears: Bool { span.map { $0.count > 1 } ?? false }

    public func date(of episode: Track) -> PartialDate? { dates[episode.id] }
}

private extension Track {
    var day: PartialDate? { PartialDate(tag: date) ?? PartialDate(year: year) }
}
