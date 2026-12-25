import RainyAPI
import RainyModel
import Testing
@testable import RainyScreens

private let offline = APIError.unreachable(.notConnectedToInternet)

@MainActor
struct LoaderTests {
    private let loader = Loader<String>()

    @Test func whatIsThereIsNotLoadedAgainForTheSameVersion() async {
        await loader.update(to: 1) { "first" }
        await loader.update(to: 1) { "second" }
        #expect(loader.value == "first")
        await loader.update(to: 2) { "second" }
        #expect(loader.value == "second")
    }

    @Test func anErrorTakesNothingAwayAndIsTriedAgain() async {
        await loader.update(to: 1) { "content" }
        await loader.update(to: 2) { () throws(APIError) in throw offline }
        #expect(loader.value == "content")
        #expect(loader.error == offline)
        await loader.update(to: 2) { "again" }
        #expect(loader.value == "again")
        #expect(loader.error == nil)
    }

    @Test func tryingAgainIsForWhatWasAskedLast() async {
        await loader.update(to: 1) { "first" }
        await loader.update(to: 2) { [loader] () throws(APIError) in
            // The first time, there is no connection.
            if loader.error == nil { throw offline }
            return "second"
        }
        #expect(loader.value == "first")
        await loader.reload()
        #expect(loader.value == "second")
        await loader.update(to: 2) { "again" }
        #expect(loader.value == "second")
        await loader.update(to: 1) { "first" }
        #expect(loader.value == "first")
    }

    @Test func leavingTheScreenIsNoError() async {
        await loader.update(to: 1) { () throws(APIError) in throw .canceled }
        #expect(loader.error == nil)
        #expect(!loader.isLoading)
    }

    @Test func anOlderAnswerDoesNotReplaceANewerOne() async throws {
        let (gate, open) = AsyncStream<Never>.makeStream()
        let slow = Task {
            await loader.update(to: 1) {
                for await _ in gate {}
                return "old"
            }
        }
        try await until { loader.isLoading }
        await loader.update(to: 2) { "new" }
        open.finish()
        await slow.value
        #expect(loader.value == "new")
        #expect(!loader.isLoading)
    }

    /// It was asked for before the change, so it can be from before the change.
    @Test func anAnswerOnItsWayDoesNotUndoAChange() async throws {
        await loader.update(to: 1) { "old" }
        let (gate, open) = AsyncStream<Never>.makeStream()
        let slow = Task {
            await loader.reload {
                for await _ in gate {}
                return "old"
            }
        }
        try await until { loader.isLoading }
        loader.replace(with: "changed")
        #expect(!loader.isLoading)
        open.finish()
        await slow.value
        #expect(loader.value == "changed")
        await loader.update(to: 2) { "changed, from the server" }
        #expect(loader.value == "changed, from the server")
    }

    // MARK: From last time

    /// Waits until a test lets it go on.
    private struct Gate {
        private let stream = AsyncStream<Never>.makeStream()
        func open() { stream.continuation.finish() }
        func pass() async { for await _ in stream.stream {} }
    }

    @Test func whatWasThereLastTimeIsShownUntilTheAnswer() async throws {
        let gate = Gate()
        let loading = Task {
            await loader.update(to: 1, last: { "old" }, {
                await gate.pass()
                return "new"
            })
        }
        try await until { loader.value == "old" }
        #expect(loader.isFromLastTime)
        #expect(loader.isLoading)
        #expect(loader.note == nil, "The answer may be here in a moment")
        gate.open()
        await loading.value
        #expect(loader.value == "new")
        #expect(!loader.isFromLastTime)
        #expect(loader.note == nil)
    }

    @Test func whatComesAfterTheAnswerDoesNotCount() async throws {
        let gate = Gate()
        let loading = Task {
            await loader.update(to: 1, last: {
                await gate.pass()
                return "old"
            }, { "new" })
        }
        // The request does not wait for what this device keeps.
        try await until { loader.value == "new" }
        #expect(!loader.isLoading)
        gate.open()
        await loading.value
        #expect(loader.value == "new")
        #expect(!loader.isFromLastTime)
    }

    @Test(arguments: [
        offline, .invalidAnswer, .server(status: 503, code: .unavailable, retryAfter: nil),
        .server(status: 429, code: .rateLimited, retryAfter: 1),
    ])
    func whatWasThereLastTimeStaysWithoutAnAnswer(error: APIError) async {
        await loader.update(to: 1, last: { "old" }, { () throws(APIError) in throw error })
        #expect(loader.value == "old")
        #expect(loader.error == error)
        #expect(loader.note == .fromLastTime)
        await loader.update(to: 1, last: { "older" }, { "new" })
        #expect(loader.value == "new")
        #expect(loader.note == nil)
        await loader.update(to: 2, last: { "old" }, { () throws(APIError) in throw error })
        #expect(loader.value == "new")
        #expect(loader.note == .failed(error), "This is from now")
    }

    @Test func thereIsNoErrorWhileTheLastContentIsOnItsWay() async throws {
        let gate = Gate()
        let loading = Task {
            await loader.update(to: 1, last: {
                await gate.pass()
                return "old"
            }, { () throws(APIError) in throw offline })
        }
        try await until { loader.isLoading }
        for _ in 1...10 { await Task.yield() }
        #expect(loader.error == nil, "Its page would be there for a moment")
        gate.open()
        await loading.value
        #expect(loader.value == "old")
        #expect(loader.error == offline)
    }

    @Test(arguments: [404, 403])
    func whatTheServerRefusesIsGone(status: Int) async {
        let refusal = APIError.server(status: status, code: .notFound, retryAfter: nil)
        await loader.update(to: 1, last: { "old" }, { () throws(APIError) in throw offline })
        await loader.reload { () throws(APIError) in throw refusal }
        #expect(loader.value == nil)
        #expect(!loader.isFromLastTime)
        #expect(loader.error == refusal)

        // What the server gave while the app ran stays, as ever.
        await loader.update(to: 2, last: { nil }, { "new" })
        await loader.reload { () throws(APIError) in throw refusal }
        #expect(loader.value == "new")
        #expect(loader.note == .failed(refusal))
    }

    @Test func whereSomethingIsNobodyLooksBack() async {
        var looks = 0
        let last: Loader<String>.Last = {
            looks += 1
            return "old"
        }
        await loader.update(to: 1, last: last) { "new" }
        #expect(looks <= 1)
        looks = 0
        await loader.update(to: 2, last: last) { () throws(APIError) in throw offline }
        await loader.reload()
        #expect(looks == 0)
        #expect(loader.value == "new")
    }
}
