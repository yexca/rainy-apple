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

@Suite(.ownDirectory)
@MainActor
struct AppModelTests {
    private let rainy: FakeRainy
    private let credentials = MemoryCredentials()
    private let defaults = MemoryDefaults()

    init() async throws {
        rainy = try await FakeRainy()
    }

    private func app() -> AppModel {
        AppModel(credentials: credentials, defaults: defaults) { [credentials] credential, settings, _ in
            let directory = TestDirectory.url.appending(path: credential.id.uuidString)
            return AccountSession(
                APIClient(credential), in: credentials, settings: settings, directory: directory,
                archive: TestDirectory.archive(in: directory), openStore: TestDirectory.openStore,
                engine: StubEngine(), controls: StubControls()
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

    /// The app has the pictures, and the lock screen asks for them.
    @Test func theLockScreenHasThePictureOfThePlayer() async throws {
        var asked: [PlaceholderArt] = []
        var placeholder: AccountSession.Placeholder?
        let app = AppModel(credentials: credentials, defaults: defaults, picture: {
            asked.append($0)
            return picture(width: 6)
        }, makeSession: { [credentials] credential, settings, given in
            placeholder = given
            return AccountSession(
                APIClient(credential), in: credentials, settings: settings, directory: TestDirectory.url,
                archive: TestDirectory.archive(in: TestDirectory.url), openStore: TestDirectory.openStore,
                engine: StubEngine(), controls: StubControls()
            )
        })
        try await app.signIn(rainy.credential())
        let ask = try #require(placeholder)
        let song = QueueEntry(FakeRainy.tracks[0])
        let station = QueueEntry(RadioStation(id: "r", name: "Station", streamUrl: ""))
        #expect(ask(song) != nil && ask(station) != nil)
        #expect(asked == [song.placeholder, .station])
        app.mascot.showsIllustrations = false
        #expect(ask(song) == nil)
        app.mascot.showsIllustrations = true
        #expect(ask(song) != nil)
    }

    @Test func settingsStayOnTheDevice() async throws {
        let (app, account) = try await signedIn()
        account.player.setRepeatMode(.all)
        account.player.settings.quality = .kbps192
        try await until { SettingsStore(defaults).settings.quality == .kbps192 }
        await app.signOut()
        try await app.signIn(rainy.credential())
        #expect(app.account?.player.repeatMode == .all)
    }

    @Test func theMascotIsThereUntilTheListenerSaysOtherwise() {
        let app = app()
        #expect(app.mascot.showsIllustrations && app.mascot.showsCompanion)
        // Without an account: she is on the page for signing in, too.
        app.mascot.showsCompanion = false
        #expect(self.app().mascot == app.mascot)
        #expect(self.app().mascot.showsIllustrations)
    }

    @Test func settingsOfAnotherVersionKeepWhatIsKnown() throws {
        defaults.set(Data(#"{"showsIllustrations": false, "showsCompanion": "sometimes", "hat": 1}"#.utf8),
                     forKey: "mascotSettings")
        let mascot = SettingsStore(defaults).mascot
        #expect(!mascot.showsIllustrations)
        #expect(mascot.showsCompanion)
    }

    /// They are stored under the names and in the shape of the version before.
    @Test func thePlayerFindsItsSettingsFromBefore() {
        defaults.set(Data(#"{"quality": "192", "repeatMode": "all"}"#.utf8), forKey: "playerSettings")
        #expect(SettingsStore(defaults).settings.quality == .kbps192)
        #expect(SettingsStore(defaults).settings.repeatMode == .all)
    }

    @Test func coversColorTheAppUntilTheListenerTurnsThatOff() {
        let app = app()
        #expect(app.look.isImmersive)
        app.look.isImmersive = false
        #expect(!self.app().look.isImmersive)
    }

    @Test func aSettingThatAnOlderVersionDidNotKnowHasItsDefault() throws {
        #expect(try JSONDecoder().decode(LookSettings.self, from: Data("{}".utf8)) == LookSettings())
    }
}
