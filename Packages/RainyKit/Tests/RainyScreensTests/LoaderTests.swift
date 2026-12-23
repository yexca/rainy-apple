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
}
