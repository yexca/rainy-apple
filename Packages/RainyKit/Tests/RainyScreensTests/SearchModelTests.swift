import RainyAPI
import RainyModel
import Testing
@testable import RainyModel
@testable import RainyScreens

@MainActor
struct SearchModelTests {
    private let found = SearchResult(tracks: [Track(id: "t1")])

    @Test func typingOnDoesNotAskForEveryLetter() async {
        let search = SearchModel(pause: .seconds(60))
        search.text = "r"
        let first = Task {
            await search.search { _ throws(APIError) in
                Issue.record("Asked while the listener still types")
                return SearchResult()
            }
        }
        await Task.yield()
        first.cancel()
        await first.value
        #expect(search.result == nil)
    }

    @Test func resultsStayUntilTheNextOnesAreThere() async {
        let search = SearchModel(pause: .zero)
        search.text = " rain "
        await search.search { term throws(APIError) in
            #expect(term == "rain")
            return found
        }
        search.text = "rainy"
        await search.search { _ throws(APIError) in throw .invalidAnswer }
        #expect(search.result == found)
        #expect(search.error == .invalidAnswer)
        search.text = ""
        await search.search { _ throws(APIError) in found }
        #expect(search.result == nil)
        #expect(search.error == nil)
    }

    // MARK: Playlists

    private let playlists = [("p1", "Café Morning"), ("p2", "Rainy Evenings"), ("p3", "雨の日")].map { id, name in
        Playlist(id: EntityID(id), name: name)
    }

    @Test(arguments: [("cafe", ["p1"]), ("NING", ["p1", "p2"]), ("雨", ["p3"]), ("sun", [])])
    func playlistsAreFoundByName(text: String, ids: [String]) async {
        let search = SearchModel(pause: .zero)
        #expect(search.playlists(in: playlists).isEmpty)
        search.text = " \(text) "
        await search.search { _ throws(APIError) in SearchResult() }
        #expect(search.playlists(in: playlists).map(\.id.rawValue) == ids)
    }

    @Test func aPlaylistAloneIsAlsoAResult() async {
        let search = SearchModel(pause: .zero)
        search.text = "cafe"
        await search.search { _ throws(APIError) in SearchResult() }
        #expect(search.hasFound(in: playlists))
        #expect(!search.hasFound(in: []))
        search.text = "nothing"
        await search.search { _ throws(APIError) in SearchResult() }
        #expect(!search.hasFound(in: playlists))
        search.text = "rain"
        await search.search { _ throws(APIError) in found }
        #expect(search.hasFound(in: []))
    }

    @Test func playlistsChangeTogetherWithTheRest() async {
        let search = SearchModel(pause: .zero)
        search.text = "cafe"
        await search.search { _ throws(APIError) in found }
        search.text = "rainy"
        #expect(search.playlists(in: playlists).map(\.id.rawValue) == ["p1"])
        await search.search { _ throws(APIError) in found }
        #expect(search.playlists(in: playlists).map(\.id.rawValue) == ["p2"])
        search.text = ""
        await search.search { _ throws(APIError) in found }
        #expect(search.playlists(in: playlists).isEmpty)
        #expect(!search.hasFound(in: playlists))
    }
}
