import RainyAPI
import RainyModel

extension Account {
    /// Every artist with an album, by name. A list with a letter index needs all of them.
    public func artists() async throws(APIError) -> [ArtistSection] {
        var artists: [Artist] = []
        while true {
            let page = try await send(.artists(ArtistQuery(sort: .name), offset: artists.count, limit: 1000))
            artists += page.items
            if page.items.isEmpty || artists.count >= page.total { break }
        }
        return ArtistSection.sections(of: artists)
    }
}
