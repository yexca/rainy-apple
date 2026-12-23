import RainyAPI
import RainyModel

extension Account {
    /// Every artist with an album by letter, for a query that sorts by name. A letter index needs all of them.
    func artists(_ query: ArtistQuery) async throws(APIError) -> [ArtistSection] {
        var artists: [Artist] = []
        while true {
            let page = try await send(.artists(query, offset: artists.count, limit: 1000))
            artists += page.items
            if page.items.isEmpty || artists.count >= page.total { break }
        }
        return ArtistSection.sections(of: artists)
    }
}
