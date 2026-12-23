import Observation
import RainyAPI
import RainyModel

/// The page with all artists. By name they come at once, in groups with a letter index. In another order, or narrowed
/// down, they are a list that is loaded page by page.
@MainActor @Observable
public final class ArtistsModel {
    public enum Content: Equatable { case letters([ArtistSection]), list }

    private struct Letters: Sendable {
        var order: SortOrder?
        var sections: [ArtistSection]
    }

    private struct LettersVersion: Hashable {
        var account: Account.Version
        var order: SortOrder?
    }

    /// The artists of `Content.list`.
    public let list = PagedList<Artist, ArtistQuery>()
    private let letters = Loader<Letters>()

    /// The query of what is on the screen. It stays there until the next one is answered.
    private var shown: ArtistQuery?
    private var wanted: ArtistQuery?

    public init() {}

    /// nil before the first answer.
    public var content: Content? {
        guard let shown else { return nil }
        return shown.isByLetter ? letters.value.map { .letters($0.sections) } : .list
    }

    /// Why the last try failed.
    public var error: APIError? { wanted?.isByLetter == true ? letters.error : list.error }

    public func load(_ query: ArtistQuery, from account: Account) async {
        wanted = query
        if query.isByLetter {
            let version = LettersVersion(account: account.version, order: query.order)
            await letters.update(to: version) { () async throws(APIError) in
                Letters(order: query.order, sections: try await account.artists(query))
            }
        } else {
            await list.update(to: account.version(for: query), query: query) { query, offset, limit throws(APIError) in
                try await account.send(.artists(query, offset: offset, limit: limit))
            }
        }
        showWhatIsWanted()
    }

    /// Asks again for what is wanted, which is not on the screen yet when it failed before.
    public func reload() async {
        if wanted?.isByLetter == true { await letters.reload() } else { await list.reload() }
        showWhatIsWanted()
    }

    private func showWhatIsWanted() {
        guard let wanted else { return }
        let isThere = if wanted.isByLetter {
            letters.value.map { $0.order == wanted.order } ?? false
        } else {
            list.query == wanted
        }
        if isThere { shown = wanted }
    }
}

private extension ArtistQuery {
    /// Letters make sense for all artists by name only.
    var isByLetter: Bool { sort == .name && filter.isEmpty }
}
