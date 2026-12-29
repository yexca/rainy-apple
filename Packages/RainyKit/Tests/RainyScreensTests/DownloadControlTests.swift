import Foundation
import RainyAPI
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyScreens

/// The buttons, the menus, and the page of the downloads.
@Suite(.ownDirectory)
@MainActor
struct DownloadControlTests {
    private let rainy: FakeRainy
    private let directory = TestDirectory.url.appending(path: "account")
    private let navigator = Navigator()
    private let album = DownloadItem.album(Album(id: "a1"))
    private let songs = FakeRainy.album("a1", ["s1", "s2"]).tracks

    init() async throws {
        rainy = try await FakeRainy()
        rainy.change {
            $0.albums = [FakeRainy.album("a1", ["s1", "s2"]), FakeRainy.album("a2", ["n1"])]
            $0.playlists = [.init(id: "p1", name: "Showers", trackIds: ["s1"])]
            $0.stars = ["track/s2"]
        }
    }

    private func signIn(at time: ManualTime? = nil) async throws -> Account {
        let account = try await Account.signedIn(to: rainy, in: directory, time: time)
        try await until { account.session.downloads.canDownload }
        return account
    }

    private func finish(_ account: Account) async throws {
        try await until("the downloads") {
            let downloads = account.session.downloads
            return !downloads.collections.isEmpty && downloads.progress == nil
                && downloads.collections.allSatisfy { $0.state != .running }
        }
    }

    private func control(_ account: Account, _ item: DownloadItem) -> DownloadControl? {
        account.downloadControl(for: item)
    }

    // MARK: The button of an album, a playlist, and the favorites

    @Test func theButtonGoesFromOneStateToTheNext() async throws {
        let account = try await signIn()
        let open = rainy.hold(["s1", "s2"])
        defer { open.finish() }
        #expect(control(account, album) == DownloadControl(status: .absent, actions: [.download]))
        #expect(control(account, album)?.action == .download)

        navigator.perform(.download, on: album, for: account)
        #expect(control(account, album) == DownloadControl(status: .running, actions: [.stop, .remove]))
        #expect(control(account, album)?.action == .stop)
        try await until { account.downloadProgress(of: album) > 0.3 }

        navigator.perform(.stop, on: album, for: account)
        #expect(control(account, album) == DownloadControl(status: .stopped, actions: [.resume, .remove]))
        #expect(control(account, album)?.action == .resume)

        open.finish()
        navigator.perform(.resume, on: album, for: account)
        #expect(control(account, album)?.status == .running)
        try await finish(account)
        #expect(control(account, album) == DownloadControl(status: .finished, actions: [.remove]))
        #expect(control(account, album)?.action == .remove)
        #expect(account.downloadProgress(of: album) == 1)
    }

    @Test(arguments: [DownloadItem.playlist(Playlist(id: "p1")), .favorites])
    func listsHaveTheSameButton(item: DownloadItem) async throws {
        let account = try await signIn()
        #expect(control(account, item)?.actions == [.download])
        navigator.perform(.download, on: item, for: account)
        try await finish(account)
        #expect(control(account, item) == DownloadControl(status: .finished, actions: [.remove]))
    }

    @Test func anAlbumIsOnlyRemovedWhenTheListenerSaysSo() async throws {
        let account = try await signIn()
        navigator.perform(.download, on: album, for: account)
        try await finish(account)
        navigator.perform(.remove, on: album, for: account)
        #expect(navigator.downloadRemoval.isAsking)
        #expect(navigator.downloadRemoval.item == album)
        #expect(control(account, album)?.status == .finished)
        navigator.removeDownload(from: account)
        #expect(control(account, album)?.status == .absent)
        #expect(!account.isHere(songs[0]))
    }

    /// The server does not know the song any more, or has lost its file.
    @Test(arguments: [true, false])
    func removingSaysWhenItTakesTheLastCopy(isGone: Bool) async throws {
        let time = ManualTime()
        let account = try await signIn(at: time)
        navigator.perform(.download, on: album, for: account)
        try await finish(account)
        navigator.perform(.remove, on: album, for: account)
        #expect(navigator.downloadRemoval.loss == .nothing)
        #expect(account.loss(with: .song(songs[0])) == .nothing)

        rainy.change { if isGone { $0.gone = ["s1"] } else { $0.missing = ["s1"] } }
        time.pass(900)
        account.session.downloads.libraryChanged()
        try await until("the check") { account.loss(with: .song(songs[0])) == .everything }
        #expect(account.isHere(songs[0]))
        #expect(account.loss(with: .song(songs[1])) == .nothing)
        navigator.perform(.remove, on: album, for: account)
        #expect(navigator.downloadRemoval.loss == .some)
        #expect(account.songsOnlyHere.map(\.id) == ["s1"], "The page of the album has what the server has")

        // Another download that has the song keeps it.
        account.perform(.download, on: songs[0])
        #expect(account.isHere(songs[0]))
        #expect(account.loss(with: album) == .nothing)
        #expect(account.loss(with: .song(songs[0])) == .everything)
        #expect(account.lossWithDownloads == .some)
        #expect(account.songsOnlyHere.isEmpty, "It is among the songs that were downloaded by themselves")

        account.perform(.remove, on: songs[0])
        #expect(account.lossWithDownloads == .nothing)
    }

    @Test func whatCannotBeHadCanBeTriedAgain() async throws {
        rainy.change { $0.music.files = ["s1": Data("noise".utf8)] }
        let account = try await signIn()
        let list = DownloadItem.playlist(Playlist(id: "p1"))
        navigator.perform(.download, on: list, for: account)
        try await finish(account)
        #expect(control(account, list) == DownloadControl(status: .finished, actions: [.retry, .remove]))
        #expect(control(account, list)?.action == .remove, "The button says what it is, and that is finished")
        #expect(account.downloadedCollections.first?.problems.map(\.reason) == [.unrecognized])
        rainy.change { $0.music.files = [:] }
        navigator.perform(.retry, on: list, for: account)
        try await finish(account)
        #expect(control(account, list)?.actions == [.remove])
    }

    // MARK: Who may not download

    @Test func whoMayNotDownloadIsOfferedNothing() async throws {
        rainy.change { $0.music.mayDownload = false }
        let account = try await Account.signedIn(to: rainy, in: directory)
        try await until { account.session.downloads.pause == .notAllowed }
        #expect(control(account, album) == nil)
        #expect(control(account, .favorites) == nil)
        #expect(control(account, .song(songs[0])) == nil)
        #expect(!account.hasDownloads)
    }

    @Test func theDemoIsOfferedNothing() async throws {
        let account = try await Account.signedIn(to: rainy, token: nil, in: directory)
        try await until { account.session.downloads.pause == .notAllowed }
        #expect(control(account, album) == nil)
        #expect(!account.hasDownloads)
    }

    @Test func whoMayNotDownloadAnyMoreKeepsWhatIsHere() async throws {
        let time = ManualTime()
        let account = try await signIn(at: time)
        let open = rainy.hold(["n1"])
        defer { open.finish() }
        let other = DownloadItem.album(Album(id: "a2"))
        navigator.perform(.download, on: album, for: account)
        try await finish(account)
        navigator.perform(.download, on: other, for: account)
        rainy.change { $0.music.mayDownload = false }
        time.pass(900)
        account.session.downloads.libraryChanged()
        try await until { !account.session.downloads.canDownload }

        #expect(control(account, .album(Album(id: "a3"))) == nil)
        #expect(control(account, album)?.actions == [.remove])
        #expect(control(account, .song(songs[0]))?.actions == [.remove])
        #expect(control(account, other)?.actions == [.stop, .remove])
        navigator.perform(.stop, on: other, for: account)
        #expect(control(account, other) == DownloadControl(status: .stopped, actions: [.remove]))
        #expect(account.hasDownloads)
    }

    // MARK: Songs

    @Test func aSongOffersWhatFitsItsState() async throws {
        let account = try await signIn()
        let open = rainy.hold(["s1"])
        defer { open.finish() }
        let song = DownloadItem.song(songs[0])
        #expect(control(account, song)?.actions == [.download])
        #expect(account.downloadMark(of: "s1") == nil)

        account.perform(.download, on: songs[0])
        #expect(control(account, song) == DownloadControl(status: .running, actions: [.remove]))
        try await until { account.downloadMark(of: "s1").map { $0 != .coming(0) } ?? false }
        guard case .coming(let progress) = account.downloadMark(of: "s1") else { throw Unexpected() }
        #expect(progress > 0.3 && progress < 1)
        open.finish()
        try await finish(account)
        #expect(control(account, song) == DownloadControl(status: .finished, actions: [.remove]))
        #expect(account.downloadMark(of: "s1") == .here)

        // Nobody asks: it is one song.
        account.perform(.remove, on: songs[0])
        #expect(!navigator.downloadRemoval.isAsking)
        #expect(control(account, song)?.actions == [.download])
        #expect(account.downloadMark(of: "s1") == nil)
    }

    private struct Unexpected: Error {}

    @Test func aSongOfAStoppedAlbumDoesNotLookLikeItIsComing() async throws {
        let account = try await signIn()
        let open = rainy.hold(["s1", "s2"])
        defer { open.finish() }
        navigator.perform(.download, on: album, for: account)
        try await until { account.downloadProgress(of: album) > 0.3 }
        #expect(account.downloadMark(of: "s2") != nil)
        navigator.perform(.stop, on: album, for: account)
        try await until { account.downloadMark(of: "s2") == nil }
        #expect(control(account, .song(songs[1]))?.actions == [.download])
    }

    @Test func aSongThatCannotBeHadCanBeWantedAgainOrLeave() async throws {
        rainy.change { $0.missing = ["s1"] }
        let account = try await signIn()
        let here = songs[0]
        // The page is from before the file went away.
        account.perform(.download, on: here)
        try await finish(account)
        #expect(control(account, .song(here))?.actions == [.download, .remove])
        #expect(account.downloadMark(of: "s1") == nil)
        #expect(account.downloadedSongs.map(\.state) == [.failed(.missing)])

        var missing = songs[1]
        missing.missing = true
        #expect(control(account, .song(missing)) == nil, "The server has nothing to send")
    }

    // MARK: The section

    @Test func theSectionIsThereWhenItHasAUse() async throws {
        rainy.change { $0.music.mayDownload = false }
        let account = try await Account.signedIn(to: rainy, in: directory)
        try await until { account.session.downloads.pause == .notAllowed }
        #expect(navigator.sections(for: account) == [.albums, .artists, .songs, .favorites, .listening, .radio])
        // The page the listener is on does not go away.
        navigator.place = .section(.downloads)
        #expect(navigator.sections(for: account).contains(.downloads))
        navigator.place = .home

        rainy.change { $0.music.mayDownload = true }
        account.session.enterForeground()
        try await until { account.session.downloads.canDownload }
        #expect(navigator.sections(for: account) == LibrarySection.allCases)
        #expect(LibrarySection.allCases == [.albums, .artists, .songs, .favorites, .downloads, .listening, .radio])
    }

    // MARK: The settings

    @Test func theSettingsSayWhyNothingCanBeDownloaded() async throws {
        let account = try await signIn()
        #expect(account.downloadObstacle == nil)
        for (pause, obstacle) in [
            (DownloadPause.noSpace, DownloadObstacle.noSpace), (.noStorage, .noStorage), (.needsWiFi, nil),
            (.lowDataMode, nil),
        ] {
            account.session.downloads.hold(pause)
            #expect(account.downloadObstacle == obstacle)
        }
        // Another copy of the app has the database.
        let second = try await Account.signedIn(to: rainy, in: directory)
        try await until { second.downloadObstacle == .noStorage }
        #expect(!second.hasDownloads)
    }

    @Test func onlyTheServerCanAllowDownloads() async throws {
        let demo = try await Account.signedIn(to: rainy, token: nil)
        #expect(demo.downloadObstacle == .demo)
        rainy.change { $0.music.mayDownload = false }
        let account = try await Account.signedIn(to: rainy, in: directory)
        try await until { account.downloadObstacle == .notAllowed }
        #expect([DownloadObstacle.demo, .notAllowed, .noSpace, .noStorage].map(\.isFinal) == [true, true, false, false])
    }

    @Test func everythingCanBeRemovedAtOnce() async throws {
        let time = ManualTime()
        let account = try await signIn(at: time)
        navigator.perform(.download, on: album, for: account)
        account.perform(.download, on: FakeRainy.tracks[0])
        try await finish(account)
        #expect(account.lossWithDownloads == .nothing)
        rainy.change { $0.gone = ["t1"]; $0.songs = [] }
        time.pass(900)
        account.session.downloads.libraryChanged()
        try await until("the check") { account.lossWithDownloads == .some }

        account.removeAllDownloads()
        #expect(account.downloadedCollections.isEmpty && account.downloadedSongs.isEmpty)
        #expect((account.downloadedCount, account.downloadedByteCount) == (0, 0))
        #expect(account.lossWithDownloads == .nothing)
        #expect(!account.isHere(songs[0]))
    }

    // MARK: The page

    @Test func thePageHasEverythingWithTheLatestFirst() async throws {
        let account = try await signIn()
        #expect(account.downloadActivity == nil)
        navigator.perform(.download, on: album, for: account)
        navigator.perform(.download, on: .favorites, for: account)
        account.perform(.download, on: FakeRainy.tracks[0])
        navigator.perform(.download, on: .playlist(Playlist(id: "p1")), for: account)
        account.perform(.download, on: FakeRainy.tracks[1])
        try await finish(account)
        #expect(account.downloadedCollections.map(\.target) == [.playlist("p1"), .favorites, .album("a1")])
        #expect(account.downloadedCollections.map(\.page) == [.playlist("p1"), .section(.favorites), .album("a1")])
        #expect(account.downloadedCollections.map(\.item.target) == account.downloadedCollections.map(\.target))
        #expect(account.downloadedSongs.map(\.id) == ["t2", "t1"])
        #expect(account.downloadActivity == nil)

        account.playDownloads(shuffled: false)
        #expect(Set(account.player.queue.compactMap(\.track?.id)) == ["s1", "s2", "t1", "t2"])
        #expect(account.player.queue.count == 4)
    }

    @Test func thePageSaysWhatIsOnItsWayAndWhyItStands() async throws {
        let account = try await signIn()
        let open = rainy.hold(["s1", "s2"])
        defer { open.finish() }
        navigator.perform(.download, on: album, for: account)
        try await until { account.downloadActivity?.progress ?? 0 > 0.3 }
        #expect(account.downloadActivity?.remaining == 2)
        #expect(account.downloadActivity?.pause == nil)
        #expect(account.downloadActivity?.canRetry == false)

        rainy.server.isOffline = true
        try await until { account.downloadActivity?.pause == .noAnswer }
        #expect(account.downloadActivity?.canRetry == true)
        #expect(account.downloadActivity?.remaining == 2)
        try await until { account.session.downloads.hasGivenUp }
        rainy.server.isOffline = false
        open.finish()
        account.retryDownloads()
        try await finish(account)
        #expect(account.downloadActivity == nil)
    }

    @Test(arguments: [
        (DownloadPause.noAnswer, true), (.noSpace, true), (.noStorage, true), (.notAllowed, true),
        (.needsWiFi, false), (.lowDataMode, false), (.signedOut, false),
    ])
    func tryingAgainIsOfferedWhereItCanHelp(pause: DownloadPause, canRetry: Bool) {
        #expect(DownloadActivity(progress: 0, remaining: 1, pause: pause).canRetry == canRetry)
    }

    // MARK: What only this device has

    /// The usual page would ask the server, hear that there is no such album, and show nothing.
    @Test func anAlbumThatTheServerRemovedStillOpensAndPlays() async throws {
        let time = ManualTime()
        let account = try await signIn(at: time)
        navigator.perform(.download, on: album, for: account)
        try await finish(account)
        rainy.change {
            // The server hides an album without a file.
            $0.missing = ["s1", "s2"]
            $0.intercept = { request, reply in
                guard request.path == "/api/albums/a1" else { return false }
                try await FakeRainy.notFound(reply)
                return true
            }
        }
        time.pass(900)
        account.session.downloads.libraryChanged()
        try await until("the check") { account.downloadedCollections.first?.isGone == true }

        let collection = try #require(account.downloadedCollections.first)
        #expect(collection.page == .download(.album("a1")))
        #expect(collection.album?.name == "Album a1")
        #expect(account.songsOnlyHere.isEmpty, "Its own page shows them")
        #expect(account.downloadedTracks(of: .album("a1")).map(\.id) == ["s1", "s2"])
        account.playDownload(.album("a1"), from: 1)
        #expect(account.player.queue.map(\.track?.id) == ["s1", "s2"])
        #expect(account.player.currentIndex == 1)

        // When it is removed, nothing is left for its page.
        navigator.open(.download(.album("a1")))
        navigator.perform(.remove, on: collection.item, for: account)
        #expect(navigator.downloadRemoval.loss == .everything)
        navigator.removeDownload(from: account)
        #expect(navigator.page == nil)
        #expect(account.downloadedCollections.isEmpty)
    }

    @Test func aDownloadPlaysWithoutTheSongsThatAreNotHere() async throws {
        rainy.change {
            $0.music.files = ["s1": Data("noise".utf8)]
            $0.playlists[0].trackIds = ["s1", "s2"]
        }
        let account = try await signIn()
        navigator.perform(.download, on: .playlist(Playlist(id: "p1")), for: account)
        try await finish(account)
        #expect(account.downloadedTracks(of: .playlist("p1")).map(\.id) == ["s1", "s2"])
        account.playDownload(.playlist("p1"), from: 1)
        #expect(account.player.queue.map(\.track?.id) == ["s2"])
        #expect(account.player.currentIndex == 0)
    }
}
