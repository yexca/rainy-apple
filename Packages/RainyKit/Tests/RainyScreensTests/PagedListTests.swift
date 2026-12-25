import RainyAPI
import RainyModel
import Testing
@testable import RainyModel
@testable import RainyScreens

@MainActor
struct PagedListTests {
    /// Songs `t0`, `t1`, … behind an API that counts what it was asked for.
    @MainActor
    private final class Songs {
        var ids: [String]
        var asked: [Range<Int>] = []
        var queries: [String] = []
        var error: APIError?
        /// Happens once, between the next question and its answer.
        var meanwhile: (() async -> Void)?

        init(_ count: Int) { ids = (0..<count).map { "t\($0)" } }

        func page(_ query: String, _ offset: Int, _ limit: Int) async throws(APIError) -> Page<Track> {
            asked.append(offset..<offset + limit)
            queries.append(query)
            if let error { throw error }
            let items = ids.dropFirst(offset).prefix(limit).map { Track(id: EntityID($0)) }
            let page = Page(items: items, total: ids.count)
            if let happens = meanwhile {
                meanwhile = nil
                await happens()
            }
            return page
        }
    }

    private let list = PagedList<Track, String>(pageSize: 10)
    private var ids: [String] { list.items.map(\.id.rawValue) }

    @Test func pagesFollowTheListener() async throws {
        let songs = Songs(25)
        await list.update(to: 1, query: "a", songs.page)
        #expect(list.items.count == 10)
        #expect(list.total == 25)
        await list.appeared(list.items[2])
        #expect(list.items.count == 10)
        await list.appeared(list.items[9])
        await list.appeared(list.items[19])
        #expect(ids == songs.ids)
        #expect(!list.hasMore)
        await list.appeared(try #require(list.items.last))
        #expect(songs.asked == [0..<10, 10..<20, 20..<30])
    }

    @Test func aSongThatMovedToTheNextPageIsListedOnce() async {
        let songs = Songs(15)
        await list.update(to: 1, query: "a", songs.page)
        songs.ids.insert("new", at: 0)
        await list.loadMore()
        #expect(Set(ids).count == ids.count)
        #expect(!list.hasMore)
    }

    @Test func aChangeOfTheLibraryKeepsTheLength() async {
        let songs = Songs(30)
        await list.update(to: 1, query: "a", songs.page)
        await list.loadMore()
        songs.ids.removeFirst()
        await list.update(to: 2, query: "a", songs.page)
        #expect(ids == Array(songs.ids.prefix(20)))
        await list.update(to: 2, query: "b", songs.page)
        #expect(list.items.count == 10)
    }

    @Test func aFailedPageWaitsForTheListener() async {
        let songs = Songs(30)
        await list.update(to: 1, query: "a", songs.page)
        songs.error = .invalidAnswer
        await list.appeared(list.items[9])
        #expect(list.error == .invalidAnswer)
        #expect(list.items.count == 10)
        songs.error = nil
        await list.appeared(list.items[9])
        #expect(list.items.count == 10)
        await list.loadMore()
        #expect(list.items.count == 20)
        #expect(list.error == nil)
    }

    @Test func theEndThatWasReachedWhileTheListLoadsAgainIsNotForgotten() async {
        let songs = Songs(30)
        await list.update(to: 1, query: "a", songs.page)
        songs.meanwhile = { [list] in await list.appeared(list.items[9]) }
        await list.update(to: 2, query: "a", songs.page)
        #expect(list.items.count == 20)
        // Now the list loads again while its next page is on its way.
        songs.meanwhile = { [list] in await list.update(to: 3, query: "a", songs.page) }
        await list.loadMore()
        #expect(ids == songs.ids)
        #expect(!list.isLoading)
    }

    @Test func goingBackToAnOrderStaysThere() async {
        let songs = Songs(30)
        await list.update(to: 1, query: "a", songs.page)
        // The listener changes their mind before the answer is there.
        songs.meanwhile = { [list] in
            withUnsafeCurrentTask { $0?.cancel() }
            await list.update(to: 1, query: "a", songs.page)
        }
        await Task { await list.update(to: 1, query: "b", songs.page) }.value
        #expect(!list.isLoading)
        await list.update(to: 1, query: "a", songs.page)
        #expect(songs.queries == ["a", "b"])
        await list.reload()
        #expect(songs.queries == ["a", "b", "a"])
    }

    @Test func theQueryIsTheOneOfWhatIsThere() async {
        let songs = Songs(30)
        #expect(list.query == nil)
        await list.update(to: 1, query: "a", songs.page)
        songs.meanwhile = { [list] in #expect(list.query == "a") }
        await list.update(to: 1, query: "b", songs.page)
        #expect(list.query == "b")
    }

    @Test func goingBackLeavesTheErrorOfTheOtherQueryBehind() async {
        let songs = Songs(30)
        await list.update(to: 1, query: "a", songs.page)
        songs.error = .invalidAnswer
        await list.update(to: 1, query: "b", songs.page)
        #expect(list.error == .invalidAnswer)
        #expect(list.query == "a")
        await list.update(to: 1, query: "a", songs.page)
        #expect(list.error == nil)
    }

    @Test func goingBackStillLoadsTheEndThatWasReached() async {
        let songs = Songs(30)
        await list.update(to: 1, query: "a", songs.page)
        songs.meanwhile = { [list] in
            // The next page is on its way when the listener types, and takes that back.
            songs.meanwhile = {
                withUnsafeCurrentTask { $0?.cancel() }
                await Task { await list.update(to: 1, query: "a", songs.page) }.value
            }
            await Task { await list.update(to: 1, query: "b", songs.page) }.value
        }
        await list.loadMore()
        #expect(list.query == "a")
        #expect(list.items.count == 20)
        #expect(!list.isLoading)
    }

    @Test func playingASongQueuesWhatIsAroundIt() async {
        let songs = Songs(100)
        await list.update(to: 1, query: "a", songs.page)
        let start = await list.stretch(around: 3, count: 40)
        #expect(start.items.map(\.id.rawValue) == Array(songs.ids[..<40]))
        #expect(start.index == 3)
        for _ in 0..<5 { await list.loadMore() }
        let middle = await list.stretch(around: 50, count: 40)
        #expect(middle.items.map(\.id.rawValue) == Array(songs.ids[30..<70]))
        #expect(middle.index == 20)
    }

    @Test func theChosenSongPlaysAlthoughTheListChanges() async {
        let songs = Songs(100)
        await list.update(to: 1, query: "a", songs.page)
        songs.meanwhile = { [list] in
            songs.ids = ["t50"]
            await list.update(to: 2, query: "a", songs.page)
        }
        let found = await list.stretch(around: 9, count: 40)
        #expect(list.items.count == 1)
        #expect(found.items[found.index].id == "t9")
    }

    @Test func withoutAConnectionWhatIsLoadedPlays() async {
        let songs = Songs(100)
        await list.update(to: 1, query: "a", songs.page)
        songs.error = .invalidAnswer
        let found = await list.stretch(around: 3, count: 40)
        #expect(found.items.count == 10)
        #expect(found.index == 3)
    }

    // MARK: From last time

    /// The first page, as it was when the library had other songs.
    private func last(_ ids: String..., total: Int) -> PagedList<Track, String>.Last {
        { _ in Page(items: ids.map { Track(id: EntityID($0)) }, total: total) }
    }

    @Test func aListFromLastTimeGivesWayToTheAnswer() async throws {
        let songs = Songs(15)
        songs.meanwhile = { [list] in
            try? await until { !list.items.isEmpty }
            #expect(list.items.map(\.id) == ["old", "t0"])
            #expect(list.query == "a")
            #expect(list.isFromLastTime)
            #expect(list.note == nil)
        }
        await list.update(to: 1, query: "a", last: last("old", "t0", total: 2), songs.page)
        #expect(ids == Array(songs.ids.prefix(10)))
        #expect(list.total == 15)
        #expect(!list.isFromLastTime)
    }

    @Test func aListWithoutAnAnswerEndsWithItsFirstPageUntilThereIsOne() async throws {
        let songs = Songs(25)
        songs.error = .unreachable(.notConnectedToInternet)
        let last = last("gone", "t0", "t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", total: 26)
        await list.update(to: 1, query: "a", last: last, songs.page)
        #expect(list.items.count == 10)
        #expect(list.note == .fromLastTime)
        #expect(list.hasMore)
        await list.appeared(list.items[9])
        await list.loadMore()
        #expect(list.items.count == 10)
        #expect(list.note == .fromLastTime)

        // The end asks for more. That is no page of this list any more.
        songs.error = nil
        songs.asked = []
        await list.loadMore()
        #expect(ids == Array(songs.ids.prefix(20)), "Nothing is missing, and nothing is there twice")
        #expect(songs.asked == [0..<10, 10..<20])
        #expect(list.note == nil)
        await list.loadMore()
        #expect(ids == songs.ids)
        #expect(!list.hasMore)
    }

    @Test func theEndOfTheListFromLastTimeIsNotForgotten() async {
        let songs = Songs(25)
        songs.meanwhile = { [list] in
            try? await until { !list.items.isEmpty }
            await list.appeared(list.items[1])
        }
        await list.update(to: 1, query: "a", last: last("t0", "t1", total: 25), songs.page)
        #expect(ids == Array(songs.ids.prefix(20)))
    }

    @Test func anotherOrderHasItsOwnLastTime() async {
        let songs = Songs(15)
        await list.update(to: 1, query: "a", last: last("old", total: 1), songs.page)
        songs.error = .unreachable(.timedOut)
        await list.update(to: 1, query: "b", last: last("t9", total: 15), songs.page)
        #expect(ids == ["t9"])
        #expect(list.query == "b")
        #expect(list.note == .fromLastTime)
        // Nothing was kept of this one.
        await list.update(to: 1, query: "c", last: { _ in nil }, songs.page)
        #expect(list.query == "b")
        #expect(ids == ["t9"])
        songs.error = nil
        await list.reload()
        #expect(list.query == "c")
        #expect(ids == Array(songs.ids.prefix(10)))
    }

    @Test func aListThatIsThereDoesNotLookBack() async {
        let songs = Songs(15)
        await list.update(to: 1, query: "a", songs.page)
        songs.error = .invalidAnswer
        await list.update(to: 2, query: "a", last: last("old", total: 1), songs.page)
        #expect(ids == Array(songs.ids.prefix(10)))
        #expect(list.note == .failed(.invalidAnswer))
    }

    @Test func aListThatIsRefusedIsGone() async {
        let songs = Songs(15)
        songs.error = .server(status: 403, code: .forbidden, retryAfter: nil)
        await list.update(to: 1, query: "a", last: last("old", total: 1), songs.page)
        #expect(list.items.isEmpty)
        #expect(list.total == nil)
        #expect(list.query == nil)
        #expect(list.error == songs.error)
    }

    /// Whoever keeps the first page finds it again under the same request.
    @Test func theFirstPageIsAlwaysAskedForAlone() async {
        let songs = Songs(45)
        await list.update(to: 1, query: "a", songs.page)
        for _ in 1...3 { await list.loadMore() }
        songs.asked = []
        await list.reload()
        #expect(songs.asked == [0..<10, 10..<40])
    }
}
