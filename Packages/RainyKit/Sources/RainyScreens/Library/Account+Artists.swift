import RainyAPI
import RainyModel

extension Account {
    /// Every artist with an album by letter, for a query that sorts by name. A letter index needs all of them.
    func artists(_ query: ArtistQuery) async throws(APIError) -> [ArtistSection] {
        var artists: [Artist] = []
        while true {
            let request = Endpoint.artists(query, offset: artists.count, limit: 1000)
            let page = try await send(request, keptAs: request)
            artists += page.items
            if page.items.isEmpty || artists.count >= page.total { break }
        }
        return ArtistSection.sections(of: artists)
    }

    /// The same from last time, as far as it was kept.
    func lastArtists(_ query: ArtistQuery) async -> [ArtistSection]? {
        var artists: [Artist] = []
        // The pages can be from different times, and an artist on both.
        var known: Set<Artist.ID> = []
        var offset = 0
        while let page = await session.lastAnswer(to: .artists(query, offset: offset, limit: 1000)) {
            artists += page.items.filter { known.insert($0.id).inserted }
            offset += page.items.count
            if page.items.isEmpty || offset >= page.total { return ArtistSection.sections(of: artists) }
        }
        return offset == 0 ? nil : ArtistSection.sections(of: artists)
    }
}
