import Foundation
import Observation
import RainyAPI
import RainyModel

/// What the listener chose to narrow down a list. `Navigator` keeps it while the page is open.
@MainActor @Observable
public final class ListFilterModel {
    /// As it is typed.
    public var text = ""
    public var genre: String?
    /// One year, or the ones of a decade.
    public var years: ClosedRange<Int>?
    public var isStarred = false
    /// What there is to choose from, for a list of albums or songs.
    public let genres = Loader<[Genre]>()
    /// Likewise. It is empty when there is nothing to choose.
    public let decades = Loader<[Decade]>()

    /// What the list is asked for: the text follows when the listener stops typing.
    public var filter: ListFilter { ListFilter(text: term, genre: genre, years: years, isStarred: isStarred) }

    private var term = ""
    @ObservationIgnored private let pause: Duration

    public init() { pause = .milliseconds(250) }
    init(pause: Duration) { self.pause = pause }

    /// Takes over the text as it is now. The task is canceled when the text changes.
    public func applyText() async {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard typed != term else { return }
        // Nobody types on after the field was cleared.
        if !typed.isEmpty, (try? await Task.sleep(for: pause)) == nil { return }
        if !Task.isCancelled { term = typed }
    }

    public func loadGenres(from account: Account) async {
        await genres.update(to: account.version) { () async throws(APIError) in try await account.send(.genres) }
    }

    public func loadDecades(for use: GenreUse, from account: Account) async {
        await decades.update(to: account.version) { () async throws(APIError) in
            guard let first = try await account.year(at: .ascending, of: use),
                  let last = try await account.year(at: .descending, of: use) else { return [] }
            return Decade.all(from: first, to: last)
        }
    }

    public func clear() { (text, term, genre, years, isStarred) = ("", "", nil, nil, false) }
}

private extension Account {
    /// The first or the last year in the library: the server has no list of them.
    func year(at end: RainyAPI.SortOrder, of use: GenreUse) async throws(APIError) -> Int? {
        let (first, last) = (Decade.sensible.lowerBound, Decade.sensible.upperBound)
        switch use {
        case .albums:
            let query = AlbumQuery(sort: .year, order: end, fromYear: first, toYear: last)
            return try await send(.albums(query, limit: 1)).items.first?.year
        case .songs:
            let query = TrackQuery(sort: .year, order: end, fromYear: first, toYear: last)
            return try await send(.tracks(query, limit: 1)).items.first?.year
        }
    }
}
