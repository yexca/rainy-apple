import Foundation
import LoopbackServer
import RainyAPI
import Testing
@testable import KitSupport
@testable import RainyModel
@testable import RainyScreens

@Suite(.ownDirectory)
@MainActor
struct PlaylistChoiceTests {
    private let rainy: FakeRainy
    private let account: Account
    private let choice = PlaylistChoice(SongsToAdd(Array(FakeRainy.tracks[0...1])))
    private let playlist = Playlist(id: "p1", name: "Rain")

    init() async throws {
        rainy = try await FakeRainy()
        account = try await .signedIn(to: rainy)
        rainy.change { $0.playlists = [FakeRainy.SharedList(id: "p1", name: "Rain", trackIds: ["t3"])] }
    }

    private var stored: [Track.ID] { rainy.now.playlists[0].trackIds }

    /// Lets the server take a new playlist, which it has not learned otherwise.
    private func takeNewPlaylists() {
        rainy.change {
            $0.intercept = { request, reply in
                guard request.method == "POST", request.path == "/api/playlists" else { return false }
                try await reply.send(json: #"{"id": "p2", "name": "New"}"#)
                return true
            }
        }
    }

    /// Lets every change wait for an answer until the returned function is called.
    private func holdChanges() -> () -> Void {
        let (gate, open) = AsyncStream<Never>.makeStream()
        rainy.change {
            $0.intercept = { request, _ in
                if request.method == "POST" { for await _ in gate {} }
                return false
            }
        }
        return { open.finish() }
    }

    @Test func aChoiceIsOverWhenTheServerHasTheSongs() async throws {
        let open = holdChanges()
        let adding = Task { await choice.add(to: playlist, with: account) }
        try await until { rainy.count("POST /api/playlists/p1/tracks") == 1 }
        #expect(choice.target == "p1")
        #expect(choice.isAdding)
        #expect(account.notice == nil)

        // Neither the same one again nor another one.
        #expect(await !choice.add(to: playlist, with: account))
        choice.new.name = "New"
        #expect(await !choice.create(with: account))
        open()
        #expect(await adding.value)
        #expect(!choice.isAdding)
        #expect(stored == ["t3", "t1", "t2"])
        #expect(rainy.requests.count { $0.hasPrefix("POST") } == 1)
        #expect(account.notice?.kind == .addedToPlaylist(name: "Rain"))
    }

    @Test func songsThatWereNotAddedCanBeAddedAgain() async {
        rainy.server.isOffline = true
        #expect(await !choice.add(to: playlist, with: account))
        #expect(!choice.isAdding)
        guard case .notAddedToPlaylist(name: "Rain", .unreachable) = account.notice?.kind else {
            return #expect(Bool(false), "\(String(describing: account.notice))")
        }
        rainy.server.isOffline = false
        #expect(await choice.add(to: playlist, with: account))
        #expect(stored == ["t3", "t1", "t2"])
    }

    /// The screen that asks for the password does not say what became of the songs.
    @Test func aSessionThatIsOverIsNoReasonToSayNothing() async {
        rainy.change { $0.knowsSession = false }
        #expect(await !choice.add(to: playlist, with: account))
        #expect(account.session.isSignedOut)
        guard case .notAddedToPlaylist(name: "Rain", let error) = account.notice?.kind, error.isSignedOut else {
            return #expect(Bool(false), "\(String(describing: account.notice))")
        }
        #expect(stored == ["t3"])
    }

    @Test func theNameOfANewPlaylistStaysUntilItIsThere() async {
        choice.new.name = " New "
        rainy.change { $0.knowsSession = false }
        #expect(await !choice.create(with: account))
        #expect(choice.new.name == " New ")
        #expect(!choice.isAdding)
        guard case .playlistNotCreated(name: "New", let error) = account.notice?.kind, error.isSignedOut else {
            return #expect(Bool(false), "\(String(describing: account.notice))")
        }

        rainy.change { $0.knowsSession = true }
        takeNewPlaylists()
        #expect(await choice.create(with: account))
        #expect(choice.new.name.isEmpty)
        #expect(account.notice?.kind == .addedToPlaylist(name: "New"))
    }

    @Test func aPlaylistNeedsAName() async {
        choice.new.name = "  "
        #expect(!choice.new.hasName)
        #expect(await !choice.create(with: account))
        #expect(rainy.requests.count { $0.hasPrefix("POST") } == 0)
    }
}
