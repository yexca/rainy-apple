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
}
