import Observation
import RainyAPI
import RainyModel

/// The page with all artists. By name they come at once, in groups with a letter index. In another order, or narrowed
/// down, they are a list that is loaded page by page.
@MainActor @Observable
public final class ArtistsModel {
    public enum Content: Equatable { case letters([ArtistSection]), list }

    /// The artists of `Content.list`.
    public let list = PagedList<Artist, ArtistQuery>()
    private let ascending = Loader<[ArtistSection]>()
    private let descending = Loader<[ArtistSection]>()

    /// The query of what is on the screen. It stays there until the next one is answered.
    private var shown: ArtistQuery?
    private var wanted: ArtistQuery?

    public init() {}

    /// nil before the first answer.
    public var content: Content? {
        guard let visible else { return nil }
        return visible.isByLetter ? letters(visible).value.map(Content.letters) : .list
    }

    /// Why the last try failed.
    public var error: APIError? {
        guard let wanted, wanted.isByLetter else { return list.error }
        return letters(wanted).error
    }

    /// What to say about `content` while there is some.
    public var note: ContentNote? {
        guard let wanted else { return nil }
        return ContentNote(
            isFromLastTime: isFromLastTime(visible ?? wanted), error: error,
            isLoading: wanted.isByLetter ? letters(wanted).isLoading : list.isLoading
        )
    }

    public func load(_ query: ArtistQuery, from account: Account) async {
        shown = visible
        wanted = query
        if query.isByLetter {
            await letters(query).update(to: account.version, last: { await account.lastArtists(query) }) {
                () async throws(APIError) in try await account.artists(query)
            }
        } else {
            await list.load(query, from: account)
        }
        showWhatIsWanted()
    }

    /// Asks again for what is wanted, which is not on the screen yet when it failed before.
    public func reload() async {
        if let wanted, wanted.isByLetter { await letters(wanted).reload() } else { await list.reload() }
        showWhatIsWanted()
    }

    private func letters(_ query: ArtistQuery) -> Loader<[ArtistSection]> {
        query.order == .descending ? descending : ascending
    }

    /// What is there from last time does not wait for the answer.
    private var visible: ArtistQuery? {
        guard let wanted, isFromLastTime(wanted) else { return shown }
        return wanted
    }

    private func isFromLastTime(_ query: ArtistQuery) -> Bool {
        query.isByLetter ? letters(query).isFromLastTime : list.isFromLastTime && list.query == query
    }

    private func showWhatIsWanted() {
        guard let wanted else { return }
        let isThere = wanted.isByLetter ? letters(wanted).value != nil : list.query == wanted
        if isThere { shown = wanted }
    }
}

private extension ArtistQuery {
    /// Letters make sense for all artists by name only.
    var isByLetter: Bool { sort == .name && filter.isEmpty }
}
