import Foundation
import LoopbackServer
import RainyAPI
import RainyModel
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyScreens

@MainActor
final class AppModelTests {
    private let rainy: FakeRainy
    private let credentials = MemoryCredentials()
    private let directory = FileManager.default.temporaryDirectory.appending(path: "RainyScreens-\(UUID().uuidString)")
    private let suite = "RainyScreens-\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() async throws {
        rainy = try await FakeRainy()
        defaults = try #require(UserDefaults(suiteName: suite))
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func app() -> AppModel {
        AppModel(credentials: credentials, defaults: defaults) { [credentials, directory] credential, settings in
            AccountSession(
                APIClient(credential), in: credentials, settings: settings,
                directory: directory.appending(path: credential.id.uuidString), engine: StubEngine(),
                controls: StubControls()
            )
        }
    }

    private func signedIn() async throws -> (app: AppModel, account: Account) {
        let app = app()
        try await app.signIn(rainy.credential())
        return (app, try #require(app.account))
    }

    // MARK: The start

    @Test func withoutAnAccountTheListenerSignsIn() {
        let app = app()
        app.start()
        guard case .signedOut = app.stage else { return #expect(Bool(false), "\(app.stage)") }
    }

    @Test func theAccountFromLastTimeIsThere() throws {
        try credentials.save(rainy.credential())
        let app = app()
        app.start()
        let account = try #require(app.account)
        app.start()
        #expect(app.account === account)
    }

    // MARK: Signing in again

    @Test func signingInAgainGoesOnWhereItWas() async throws {
        let (app, account) = try await signedIn()
        await account.session.restoring.value
        account.play(FakeRainy.tracks, from: 1)
        let version = account.version
        rainy.change { $0.knowsSession = false }
        await #expect(throws: APIError.self) { try await account.send(.playlists) }
        #expect(account.session.isSignedOut)
        #expect(account.notice == nil)

        rainy.change { $0.knowsSession = true }
        try await app.signIn(rainy.credential(id: account.credential.id))
        #expect(app.account === account)
        #expect(!account.session.isSignedOut)
        #expect(account.version != version)
        await account.session.restoring.value
        #expect(account.player.current?.title == "Song 2")
    }

    @Test func anotherAccountDoesNotGetWhatWasKept() async throws {
        let (app, account) = try await signedIn()
        account.searches.add("rain")
        let old = account.credential
        let new = Credential(
            id: old.id, address: old.address, userId: "u9", username: old.username, token: SessionToken("new")
        )
        try await app.signIn(new)
        #expect(app.account?.credential.id != old.id)
        #expect(app.account?.searches.texts == [])
        #expect(try credentials.credentials().map(\.userId) == ["u9"])
    }

    // MARK: Signing out

    @Test func signingOutRemovesWhatWasKept() async throws {
        let (app, account) = try await signedIn()
        account.searches.add("rain")
        await app.signOut()
        #expect(app.account == nil)
        #expect(try credentials.credentials().isEmpty)
        #expect(rainy.count("POST /api/auth/logout") == 1)
        // The search screen adds what was searched for when it closes, which is after this.
        account.searches.add("snow")
        #expect(!FileManager.default.fileExists(atPath: account.session.directory.path()))
    }

    @Test func anAccountThatCannotBeRemovedStays() async throws {
        let (app, account) = try await signedIn()
        credentials.isLocked = true
        await app.signOut()
        #expect(app.account === account)
        #expect(account.notice?.kind == .notSignedOut(.locked))
        #expect(!account.isSigningOut)
    }

    // MARK: Settings

    @Test func settingsStayOnTheDevice() async throws {
        let (app, account) = try await signedIn()
        account.player.setRepeatMode(.all)
        account.player.settings.quality = .kbps192
        try await until { SettingsStore(defaults).settings.quality == .kbps192 }
        await app.signOut()
        try await app.signIn(rainy.credential())
        #expect(app.account?.player.repeatMode == .all)
    }
}
