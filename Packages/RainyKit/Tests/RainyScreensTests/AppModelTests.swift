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

    private func app(_ task: StubTask? = nil) -> AppModel {
        AppModel(
            credentials: credentials, defaults: defaults, continuedTask: task
        ) { [credentials] credential, settings, usesCellular, _ in
            let directory = TestDirectory.url.appending(path: credential.id.uuidString)
            return AccountSession(
                APIClient(credential), in: credentials, settings: settings, directory: directory,
                archive: TestDirectory.archive(in: directory), openStore: TestDirectory.openStore,
                usesCellular: usesCellular, engine: StubEngine(), controls: StubControls()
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

    // MARK: Downloads in the background

    enum End: CaseIterable, Sendable { case signOut, sameAccount, anotherAccount, serverEndsIt, quit }

    /// The task belongs to the account and the session that download.
    @Test(arguments: End.allCases)
    func theTaskOfTheDownloadsEndsWithTheSession(_ end: End) async throws {
        rainy.change { $0.albums = [FakeRainy.album("a1", ["s1", "s2"])] }
        let open = rainy.hold(["s1", "s2"])
        defer { open.finish() }
        let task = StubTask()
        let app = app(task)
        app.enterForeground()
        try await app.signIn(rainy.credential())
        let account = try #require(app.account)
        try await until("the permission") { account.session.downloads.canDownload }
        account.perform(.download, on: .album(Album(id: "a1")))
        try await until { task.shown.last?.completedUnitCount ?? 0 > 0 }

        switch end {
        case .signOut: await app.signOut()
        case .sameAccount: try await app.signIn(rainy.credential(id: account.credential.id))
        case .anotherAccount: try await app.signIn(rainy.credential())
        case .serverEndsIt:
            rainy.change { $0.knowsSession = false }
            await #expect(throws: APIError.self) { try await account.send(.playlists) }
            try await until { !task.isRunning }
        case .quit: await app.quit()
        }
        #expect(task.ends == [false])
        #expect(task.requests.count == 1)
    }

    /// Only the app knows whether it is on the screen.
    @Test func aTaskThatIsTakenAwayStopsTheDownloadsInTheBackgroundOnly() async throws {
        rainy.change { $0.albums = [FakeRainy.album("a1", ["s1", "s2"])] }
        let open = rainy.hold(["s1", "s2"])
        defer { open.finish() }
        let task = StubTask()
        let app = app(task)
        app.enterForeground()
        try await app.signIn(rainy.credential())
        let account = try #require(app.account)
        try await until("the permission") { account.session.downloads.canDownload }
        account.perform(.download, on: .album(Album(id: "a1")))
        try await until { account.downloadActivity?.progress ?? 0 > 0.3 && task.isRunning }
        await app.enterBackground()
        #expect(task.isRunning)
        task.onExpiration()
        try await until { !task.isRunning }
        #expect(account.session.downloads.running.isEmpty)
        app.enterForeground()
        try await until { account.downloadedCount == 2 }
    }

    // MARK: Signing in as somebody else

    /// An account with a downloaded album and a star that the server did not take, whose session is over.
    private func signedOutByTheServer() async throws -> (app: AppModel, account: Account) {
        rainy.change { $0.albums = [FakeRainy.album("a1", ["s1", "s2"])] }
        let (app, account) = try await signedIn()
        try await until("the permission") { account.session.downloads.canDownload }
        account.perform(.download, on: .album(Album(id: "a1")))
        try await until("the album") { account.downloadedCount == 2 }
        rainy.change { $0.knowsSession = false }
        await account.setStarred(FakeRainy.tracks[0], true)
        try await until { account.session.isSignedOut }
        rainy.change { $0.knowsSession = true }
        return (app, account)
    }

    /// The same server, set up anew.
    private func somebodyElse(than old: Credential) -> Credential {
        Credential(id: old.id, address: old.address, userId: "u9", username: old.username, token: SessionToken("new"))
    }

    @Test func theOldAccountStaysWhenTheListenerWantsIt() async throws {
        let (app, account) = try await signedOutByTheServer()
        let new = somebodyElse(than: account.credential)
        let signingIn = Task { try await app.signIn(new) }
        try await until { app.isAskingToReplace }
        #expect(app.replacementLoss == AccountLoss(hasDownloads: true, unsentCount: 1))
        #expect(app.account === account)
        #expect(try credentials.credentials() == [account.credential], "Nothing happens before the answer")

        app.answerReplacement(false)
        #expect(try await signingIn.value == false)
        #expect(!app.isAskingToReplace)
        #expect(app.account === account)
        #expect(try credentials.credentials() == [account.credential])
        #expect(account.session.isSignedOut, "It still needs its password")
        #expect(account.session.unsentCount == 1)
        #expect(account.isHere(FakeRainy.album("a1", ["s1"]).tracks[0]))
        #expect(rainy.count("POST /api/auth/logout") == 1, "Nobody uses the new session")
    }

    @Test func theOldAccountGoesWhenTheListenerSaysSo() async throws {
        let (app, account) = try await signedOutByTheServer()
        let new = somebodyElse(than: account.credential)
        let signingIn = Task { try await app.signIn(new) }
        try await until { app.isAskingToReplace }
        app.answerReplacement(true)
        #expect(try await signingIn.value)
        let next = try #require(app.account)
        #expect(next !== account)
        #expect(try credentials.credentials() == [next.credential])
        #expect((next.credential.userId, next.credential.token) == ("u9", new.token))
        #expect(next.loss == AccountLoss(hasDownloads: false, unsentCount: 0))
        #expect(!FileManager.default.fileExists(atPath: account.session.directory.path()))
    }

    /// Two windows of a Mac may both ask for the password.
    @Test func aLaterSignInTakesOverTheQuestion() async throws {
        let (app, account) = try await signedOutByTheServer()
        let new = somebodyElse(than: account.credential)
        let first = Task { try await app.signIn(new) }
        try await until { app.isAskingToReplace }
        app.isAskingToReplace = false
        let second = Task { try await app.signIn(new) }
        #expect(try await first.value == false)
        try await until { app.isAskingToReplace }
        app.answerReplacement(true)
        #expect(try await second.value)
        #expect(app.account?.credential.userId == "u9")
    }

    @Test func signingOutAnswersTheQuestion() async throws {
        let (app, account) = try await signedOutByTheServer()
        let new = somebodyElse(than: account.credential)
        let signingIn = Task { try await app.signIn(new) }
        try await until { app.isAskingToReplace }
        await app.signOut()
        #expect(try await signingIn.value == false)
        #expect(!app.isAskingToReplace)
        #expect(app.account == nil)
        #expect(try credentials.credentials().isEmpty)
    }

    // MARK: Signing out

    @Test func signingOutTellsWhatIsLost() async throws {
        rainy.change { $0.albums = [FakeRainy.album("a1", ["s1", "s2"])] }
        let (app, account) = try await signedIn()
        try await until("the permission") { account.session.downloads.canDownload }
        #expect(account.loss == AccountLoss(hasDownloads: false, unsentCount: 0))
        #expect(account.loss.isNothing)
        rainy.server.isOffline = true
        await account.setStarred(FakeRainy.tracks[0], true)
        #expect(account.loss == AccountLoss(hasDownloads: false, unsentCount: 1))
        await account.setStarred(FakeRainy.tracks[1], true)
        #expect(account.loss.unsentCount == 2)
        await account.setStarred(FakeRainy.tracks[1], false)
        #expect(account.loss.unsentCount == 2, "Of one song, only the last star counts")
        // Nothing of it is here yet, but the listener asked for it.
        account.perform(.download, on: .album(Album(id: "a1")))
        #expect(account.loss == AccountLoss(hasDownloads: true, unsentCount: 2))

        rainy.server.isOffline = false
        account.session.enterForeground()
        try await until("the stars") { account.loss.unsentCount == 0 }
        account.removeAllDownloads()
        #expect(account.loss.isNothing)
        await app.signOut()
    }

    @Test func signingOutTellsOfTheLastCopy() async throws {
        rainy.change { $0.albums = [FakeRainy.album("a1", ["s1", "s2"])] }
        let (app, account) = try await signedIn()
        try await until("the permission") { account.session.downloads.canDownload }
        account.perform(.download, on: .album(Album(id: "a1")))
        try await until("the album") { account.downloadedCount == 2 }
        #expect(account.loss == AccountLoss(hasDownloads: true, unsentCount: 0))
        rainy.change { $0.missing = ["s1"] }
        _ = try await account.send(.album("a1"))
        try await until("the look at the album") { account.lossWithDownloads == .some }
        #expect(account.loss == AccountLoss(hasDownloads: true, hasOnlyCopies: true, unsentCount: 0))
        await app.signOut()
    }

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

    /// Lets nobody end a session on the server until the gate opens.
    private func holdLogout() -> AsyncStream<Never>.Continuation {
        let (gate, open) = AsyncStream<Never>.makeStream()
        rainy.change {
            $0.intercept = { request, _ in
                if request.path == "/api/auth/logout" { for await _ in gate {} }
                return false
            }
        }
        return open
    }

    @Test func whatIsLeftOfASignOutGoesWithTheNextStart() async throws {
        let (app, account) = try await signedIn()
        await account.session.restoring.value
        let open = holdLogout()
        let signingOut = Task { await app.signOut() }
        try await until { rainy.count("POST /api/auth/logout") == 1 }
        // The app ends here. The next one does this first.
        #expect(try credentials.credentials().isEmpty)
        await AccountSession.finishRemovals(in: TestDirectory.url)
        #expect(!FileManager.default.fileExists(atPath: account.session.directory.path()))
        open.finish()
        await signingOut.value
    }

    /// The same account has the same directory, and signing out takes it away at the end.
    @Test func signingInWaitsForSigningOut() async throws {
        let (app, account) = try await signedIn()
        let open = holdLogout()
        let signingOut = Task { await app.signOut() }
        try await until { rainy.count("POST /api/auth/logout") == 1 }
        let signingIn = Task { try await app.signIn(rainy.credential(id: account.credential.id)) }
        open.finish()
        await signingOut.value
        #expect(try await signingIn.value)
        let new = try #require(app.account)
        #expect(new !== account)
        #expect(try credentials.credentials() == [new.credential])
        await new.session.restoring.value
        #expect(FileManager.default.fileExists(atPath: new.session.directory.path()))
        await app.quit()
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
        }, makeSession: { [credentials] credential, settings, _, given in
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

    @Test func downloadsUseACellularNetworkOnlyWhenTheListenerSaysSo() async throws {
        let (app, account) = try await signedIn()
        #expect(!app.downloads.usesCellular)
        #expect(!account.session.downloads.usesCellular)
        app.downloads.usesCellular = true
        #expect(account.session.downloads.usesCellular)
        await app.quit()

        // The app starts again.
        let next = self.app()
        #expect(next.downloads.usesCellular)
        next.start()
        #expect(try #require(next.account).session.downloads.usesCellular)
        // It belongs to the device, not to an account.
        await next.signOut()
        try await next.signIn(rainy.credential())
        #expect(next.account?.session.downloads.usesCellular == true)
    }

    @Test func aSettingThatAnOlderVersionDidNotKnowHasItsDefault() throws {
        #expect(try JSONDecoder().decode(LookSettings.self, from: Data("{}".utf8)) == LookSettings())
        #expect(try JSONDecoder().decode(DownloadSettings.self, from: Data("{}".utf8)) == DownloadSettings())
    }
}
