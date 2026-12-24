import Foundation
import RainyAPI
import RainyAudio
import RainyModel
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit

private let account = ["RAINY_TEST_URL", "RAINY_TEST_USERNAME", "RAINY_TEST_PASSWORD"]
    .compactMap { ProcessInfo.processInfo.environment[$0] }

/// Plays from a real server, muted, when the environment names one. The account needs at least two songs.
@MainActor
@Suite(.enabled(if: account.count == 3), .serialized, .ownDirectory)
struct LivePlaybackTests {
    private let credentials = MemoryCredentials()

    private func signIn() async throws -> Credential {
        try await RainyServer.find(at: ServerAddress(account[0])).signIn(username: account[1], password: account[2])
    }

    private func session(_ credential: Credential) async throws -> AccountSession {
        try credentials.save(credential)
        var settings = PlayerSettings()
        settings.skipsLongTracks = false
        settings.skipsInstrumentals = false
        let client = APIClient(credential)
        let session = AccountSession(
            client, in: credentials, settings: settings, directory: TestDirectory.url,
            archive: TestDirectory.archive(in: TestDirectory.url), openStore: TestDirectory.openStore,
            engine: QueuePlayerEngine.muted(client), controls: StubControls()
        )
        await session.restoring.value
        return session
    }

    /// Waits until a second has played from here on.
    private func hear(_ player: PlayerStore, from position: TimeInterval) async throws {
        try await until("sound from \(position)") {
            player.phase == .playing && player.clock.position(at: .now) >= position + 1
        }
        #expect(player.clock.position(at: .now) < position + 5)
        #expect(player.notices.failure == nil)
    }

    @Test func playbackGoesOnInTheNextSession() async throws {
        let credential = try await signIn()
        let first = try await session(credential)
        first.enterForeground()
        let longest = TrackQuery(sort: .duration, order: .descending)
        let songs = try await first.client.send(.tracks(longest, limit: 2)).items
        try #require(songs.count == 2)

        first.player.play(songs)
        try await hear(first.player, from: 0)
        first.player.settings.quality = .kbps128
        first.player.next()
        let middle = (songs[1].duration / 2).rounded()
        first.player.seek(to: middle)
        try await hear(first.player, from: middle)
        try await until("the server says who listens") {
            first.listeners.contains { $0.trackId == songs[1].id && $0.player == AccountServices.name }
        }
        await first.close()

        let second = try await session(credential)
        #expect(second.player.queue.map(\.track?.id) == songs.map(\.id))
        #expect(second.player.currentIndex == 1)
        #expect(second.player.phase == .paused)
        #expect(second.player.notices.serverQueue == nil)
        second.player.play()
        try await hear(second.player, from: middle + 1)

        #expect(try await second.signOut())
        let error = await #expect(throws: APIError.self) { try await second.client.send(.me) }
        #expect(error?.isSignedOut == true)
    }

    @Test func aPlayIsRecordedOnce() async throws {
        let session = try await session(signIn())
        let shortest = TrackQuery(sort: .duration, order: .ascending)
        let songs = try await session.client.send(.tracks(shortest, limit: 50)).items
        let song = try #require(songs.first { $0.duration >= 3 })
        let start = Date.now
        session.player.play([song])
        try await until("the end", within: .seconds(song.duration + 30)) { session.player.phase == .paused }
        await session.enterBackground()

        let plays = try await session.client.send(.listeningHistory(from: start)).items
        #expect(plays.map(\.trackId) == [song.id])
        #expect(plays.map(\.client) == [AccountServices.name])
        #expect(try await session.client.send(.queue).trackIds == [song.id])
        #expect(try await session.signOut())
    }
}
