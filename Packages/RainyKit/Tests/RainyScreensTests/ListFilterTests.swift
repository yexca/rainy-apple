import Foundation
import Testing
@testable import RainyAPI
@testable import RainyModel
@testable import RainyScreens

@MainActor
struct ListFilterTests {
    @Test(arguments: [
        (ListFilter(), ["sort=recent", "order=desc"]),
        (ListFilter(text: "rain"), ["q=rain", "sort=recent", "order=desc"]),
        (ListFilter(genre: "J-Pop"), ["sort=recent", "order=desc", "genre=J-Pop"]),
        (ListFilter(isStarred: true), ["sort=recent", "order=desc", "starred=true"]),
        (
            ListFilter(text: "rain", genre: "J-Pop", isStarred: true),
            ["q=rain", "sort=recent", "order=desc", "genre=J-Pop", "starred=true"]
        ),
    ])
    func everyFilterReachesTheServer(filter: ListFilter, expected: [String]) throws {
        let albums = AlbumSort.recent.query(.descending, seed: 7, filter: filter)
        let songs = SongSort.recent.query(.descending, filter: filter)
        #expect(try sent(.albums(albums)) == Set(expected))
        #expect(try sent(.tracks(songs)) == Set(expected))
        // The page tells from the query whether there is nothing at all or nothing that fits.
        #expect(albums.filter == filter)
        #expect(songs.filter == filter)
    }

    @Test func randomOrderCanBeFiltered() throws {
        let query = AlbumSort.random.query(.descending, seed: 7, filter: ListFilter(genre: "Jazz"))
        #expect(try sent(.albums(query)) == ["sort=random", "seed=7", "genre=Jazz"])
    }

    @Test func everyOrderOfArtistsReachesTheServer() throws {
        let sent = try ArtistSort.allCases.map { sort in
            try self.sent(.artists(sort.query(sort.firstOrder, filter: ListFilter(text: "a"))))
        }
        #expect(sent == [
            ["q=a", "sort=name", "order=asc"], ["q=a", "sort=albumCount", "order=desc"],
            ["q=a", "sort=songCount", "order=desc"], ["q=a", "sort=recent", "order=desc"],
            ["q=a", "sort=frequent", "order=desc"], ["q=a", "sort=played", "order=desc"],
        ])
    }

    /// The query as it is sent, without what is empty and which page it is.
    private func sent<Response>(_ endpoint: Endpoint<Response>) throws -> Set<String> {
        let url = try #require(try endpoint.request(to: ServerAddress("http://127.0.0.1"), token: nil).url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Set(items.compactMap { item in
            guard !["offset", "limit"].contains(item.name), let value = item.value, !value.isEmpty else { return nil }
            return "\(item.name)=\(value)"
        })
    }

    // MARK: Typing

    @Test func theTextCountsWhenTheListenerStopsTyping() async {
        let model = ListFilterModel(pause: .seconds(60))
        model.text = "r"
        let typing = Task { await model.applyText() }
        await Task.yield()
        #expect(model.filter.isEmpty)
        typing.cancel()
        await typing.value
        #expect(model.filter.isEmpty)
    }

    @Test func theOtherFiltersCountAtOnce() async {
        let model = ListFilterModel(pause: .zero)
        model.genre = "Jazz"
        model.isStarred = true
        #expect(model.filter == ListFilter(genre: "Jazz", isStarred: true))
        model.text = " rain "
        await model.applyText()
        #expect(model.filter == ListFilter(text: "rain", genre: "Jazz", isStarred: true))
    }

    @Test func clearingDoesNotWait() async {
        let model = ListFilterModel(pause: .zero)
        model.text = "rain"
        await model.applyText()
        model.genre = "Jazz"
        model.clear()
        #expect(model.text.isEmpty)
        #expect(model.filter.isEmpty)

        let slow = ListFilterModel(pause: .seconds(60))
        slow.text = " "
        await slow.applyText()
        #expect(slow.filter.isEmpty)
    }

    // MARK: Genres

    @Test func onlyGenresThatFindSomethingAreOffered() {
        let counts = [("Ambient", 0, 4), ("Électro", 2, 9), ("Jazz", 3, 0), ("Nothing", 0, 0)]
        let genres = counts.map { name, albums, songs in
            Genre(id: EntityID(name), name: name, songCount: songs, albumCount: albums)
        }
        #expect(genres.names(for: .albums) == ["Électro", "Jazz"])
        #expect(genres.names(for: .songs) == ["Ambient", "Électro"])
        #expect(genres.names(for: .songs, matching: " elec") == ["Électro"])
        #expect(genres.names(for: .songs, matching: "jazz").isEmpty)
    }
}
