import Foundation
import LoopbackServer
import RainyAPI
import RainyModel
import Testing
@testable import KitSupport
@testable import RainyScreens

@MainActor
final class PlaylistModelTests {
    private let rainy: FakeRainy
    private let account: Account
    private let directory = URL.forOneTest
    private let model = PlaylistModel("p1")

    init() async throws {
        rainy = try await FakeRainy()
        account = try await .signedIn(to: rainy, directory: directory)
        rainy.change {
            $0.playlists = [FakeRainy.SharedList(id: "p1", name: "Rain", trackIds: ["t1", "t2", "t1", "t3", "t4"])]
        }
        await model.load(from: account)
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    private var shown: [String] { model.rows.map(\.track.id.rawValue) }
    private var stored: [String] { rainy.now.playlists.first?.trackIds.map(\.rawValue) ?? [] }
    private var version: AnyHashable { account.playlistsVersion }
    /// What was sent to change something.
    private var writes: [LoopbackServer.Request] { rainy.server.requests.filter { $0.method != "GET" } }

    private func body(_ request: LoopbackServer.Request?) throws -> NSDictionary {
        let request = try #require(request)
        return try #require(try JSONSerialization.jsonObject(with: request.body) as? NSDictionary)
    }

    /// Somebody else changes the playlist.
    private func changeElsewhere(to tracks: [Track.ID]) {
        rainy.change { $0.playlists[0].trackIds = tracks }
    }

    /// Lets every change wait for an answer until the returned function is called.
    private func holdChanges(fail: Bool) -> () -> Void {
        let (gate, open) = AsyncStream<Never>.makeStream()
        rainy.change {
            $0.intercept = { request, reply in
                guard request.method != "GET" else { return false }
                for await _ in gate {}
                if fail { try await reply.send(500, json: #"{"error":{"code":"internal","message":""}}"#) }
                return fail
            }
        }
        return { open.finish() }
    }

    // MARK: Who may change it

    @Test func theServerSaysWhoMayChangeAPlaylist() async throws {
        #expect(model.canChange(with: account))
        rainy.change { $0.playlists[0].readonly = true }
        await model.loader.reload()
        #expect(!model.canChange(with: account))
    }

    @Test func aDemoChangesNothing() async throws {
        let directory = URL.forOneTest
        defer { try? FileManager.default.removeItem(at: directory) }
        let demo = try await Account.signedIn(to: rainy, token: nil, directory: directory)
        await model.load(from: demo)
        #expect(model.loader.value?.readonly == false)
        #expect(!model.canChange(with: demo))
    }

    // MARK: Name and description

    @Test func theFormSendsWhatChanged() async throws {
        let form = try #require(model.makeForm())
        #expect(await model.save(form, with: account))
        #expect(writes.isEmpty)

        let before = version
        form.name = " Snow "
        #expect(await model.save(form, with: account))
        #expect(try body(writes.first) == ["name": "Snow"])
        #expect(model.loader.value?.playlist.name == "Snow")
        #expect(shown.count == 5)
        #expect(version != before)
    }

    @Test func aFormThatIsNotSavedSaysSo() async throws {
        let form = try #require(model.makeForm())
        form.name = ""
        #expect(await !model.save(form, with: account))
        #expect(writes.isEmpty)

        form.name = "Snow"
        rainy.server.isOffline = true
        let before = version
        #expect(await !model.save(form, with: account))
        #expect(account.notice != nil)
        #expect(model.loader.value?.playlist.name == "Rain")
        #expect(version == before)
    }

    // MARK: The order

    @Test func nothingIsSentBeforeItIsDone() async throws {
        model.startEditing()
        model.edit?.move(IndexSet(integer: 2), before: 0)
        model.edit?.remove(model.rows[4].id)
        #expect(writes.isEmpty)
        #expect(rainy.count("GET /api/playlists/p1") == 1)
        let before = version
        await model.finishEditing(with: account)
        #expect(writes.map(\.method) == ["PUT"])
        #expect(try body(writes.first) == ["trackIds": ["t1", "t1", "t2", "t3"]])
        #expect(shown == ["t1", "t1", "t2", "t3"])
        #expect(model.edit == nil)
        #expect(version != before)
    }

    @Test func anOrderThatIsTheSameIsNotSent() async {
        let asked = rainy.requests.count
        model.startEditing()
        await model.finishEditing(with: account)
        #expect(model.edit == nil)
        #expect(rainy.requests.count == asked)
    }

    @Test func anOrderDoesNotReplaceWhatChangedElsewhere() async {
        model.startEditing()
        model.edit?.move(IndexSet(integer: 0), before: 5)
        changeElsewhere(to: ["t4", "t2"])
        let before = version
        await model.finishEditing(with: account)
        #expect(writes.isEmpty)
        #expect(stored == ["t4", "t2"])
        #expect(shown == ["t4", "t2"])
        #expect(model.edit == nil)
        #expect(account.notice?.kind == .playlistChangedElsewhere)
        #expect(version != before)
    }

    @Test func anOrderThatWasNotSavedCanBeSentAgain() async throws {
        model.startEditing()
        model.edit?.remove(model.rows[0].id)
        rainy.server.isOffline = true
        await model.finishEditing(with: account)
        #expect(model.edit?.rows.count == 4)
        #expect(!model.isSaving)
        rainy.server.isOffline = false
        await model.finishEditing(with: account)
        #expect(stored == ["t2", "t1", "t3", "t4"])
        #expect(model.edit == nil)
    }

    /// The server took the first try, and its answer was lost.
    @Test func anOrderThatIsThereAlreadyIsNoConflict() async {
        model.startEditing()
        model.edit?.remove(model.rows[0].id)
        changeElsewhere(to: ["t2", "t1", "t3", "t4"])
        await model.finishEditing(with: account)
        #expect(writes.isEmpty)
        #expect(shown == ["t2", "t1", "t3", "t4"])
        #expect(account.notice == nil)
    }

    /// The page is built anew when the width changes, so "Done" can be pressed a second time.
    @Test(arguments: [false, true])
    func anOrderOnItsWayIsSentOnceWhenTheWidthChanges(fails: Bool) async throws {
        let navigator = Navigator()
        navigator.place = .playlist("p1")
        let page = navigator.playlist("p1", in: .playlist("p1"))
        await page.load(from: account)
        page.startEditing()
        page.edit?.remove(page.rows[0].id)
        let open = holdChanges(fail: fails)
        let sending = Task { await page.finishEditing(with: account) }
        try await until { writes.count == 1 }

        navigator.adapt(toNarrow: true)
        let there = navigator.playlist("p1", in: .playlists)
        #expect(there.isSaving)
        await there.finishEditing(with: account)
        open()
        await sending.value
        #expect(writes.count == 1)
        #expect(!there.isSaving)
        #expect((there.edit != nil) == fails)
        #expect((account.notice != nil) == fails)

        rainy.change { $0.intercept = nil }
        await there.finishEditing(with: account)
        #expect(writes.count == (fails ? 2 : 1))
        #expect(stored == ["t2", "t1", "t3", "t4"])
        #expect(there.rows.map(\.track.id.rawValue) == stored)
        #expect(there.edit == nil)
    }

    @Test func aRemovalOnItsWayIsSentOnceWhenTheWidthChanges() async throws {
        let navigator = Navigator()
        navigator.place = .playlists
        navigator.open(.playlist("p1"))
        let page = navigator.playlist("p1", in: .playlists)
        await page.load(from: account)
        let row = page.rows[0].id
        let open = holdChanges(fail: false)
        let sending = Task { await page.remove(row, with: account) }
        try await until { writes.count == 1 }

        navigator.adapt(toNarrow: false)
        let there = navigator.playlist("p1", in: navigator.place)
        #expect(there.rows.map(\.track.id) == ["t2", "t1", "t3", "t4"])
        await there.remove(row, with: account)
        open()
        await sending.value
        #expect(writes.count == 1)
        #expect(stored == ["t2", "t1", "t3", "t4"])
        #expect(there.rows.map(\.track.id.rawValue) == stored)
    }

    @Test func aFormOnItsWayIsSentOnce() async throws {
        let form = try #require(model.makeForm())
        form.name = "Snow"
        let open = holdChanges(fail: false)
        let sending = Task { await model.save(form, with: account) }
        try await until { writes.count == 1 }
        #expect(form.isSaving)
        #expect(await !model.save(form, with: account))
        open()
        #expect(await sending.value)
        #expect(writes.count == 1)
        #expect(!form.isSaving)
    }

    // MARK: One song

    @Test func theSecondOfTheSameSongIsRemoved() async throws {
        let before = version
        await model.remove(model.rows[2].id, with: account)
        #expect(try body(writes.first) == ["positions": [2]])
        #expect(shown == ["t1", "t2", "t3", "t4"])
        #expect(stored == shown)
        #expect(version != before)
    }

    /// The page is not loaded again between the two, and the first is still on its way when the second is chosen.
    @Test func twoSongsInARowAreTheOnesThatWereMeant() async throws {
        let open = holdChanges(fail: false)
        let (first, second) = (model.rows[0].id, model.rows[3].id)
        let removing = Task { await model.remove(first, with: account) }
        try await until { writes.count == 1 }
        #expect(shown == ["t2", "t1", "t3", "t4"])
        await model.remove(second, with: account)
        #expect(shown == ["t2", "t1", "t4"])
        open()
        await removing.value
        #expect(stored == ["t2", "t1", "t4"])
        #expect(shown == stored)
        #expect(try writes.map(body) == [["positions": [0]], ["positions": [2]]])
        #expect(account.notice == nil)
    }

    @Test func aSongRightAfterAnotherIsRemovedBeforeTheListLoadsAgain() async {
        await model.remove(model.rows[0].id, with: account)
        await model.remove(model.rows[2].id, with: account)
        #expect(stored == ["t2", "t1", "t4"])
        #expect(shown == stored)
    }

    @Test func removingLooksWhetherThePlaylistChangedElsewhere() async {
        changeElsewhere(to: ["t4", "t1", "t2"])
        await model.remove(model.rows[0].id, with: account)
        #expect(writes.isEmpty)
        #expect(shown == ["t4", "t1", "t2"])
        #expect(account.notice?.kind == .playlistChangedElsewhere)
    }

    @Test func aSongThatWasNotRemovedComesBack() async {
        rainy.server.isOffline = true
        await model.remove(model.rows[0].id, with: account)
        #expect(shown == ["t1", "t2", "t1", "t3", "t4"])
        #expect(account.notice != nil)
    }

    /// A menu can stay open while the list is loaded again.
    @Test func aRowBelongsToItsSongAfterTheListChanged() async {
        let row = model.rows[3].id
        changeElsewhere(to: ["t3", "t4"])
        await model.loader.reload()
        await model.remove(row, with: account)
        #expect(stored == ["t4"])
        await model.remove(row, with: account)
        #expect(stored == ["t4"])
    }
}
