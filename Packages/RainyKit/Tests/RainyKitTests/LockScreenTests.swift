import CoreGraphics
import Foundation
import MediaPlayer
import RainyAPI
import RainyPlayer
import RainyStore
import Testing
@testable import KitSupport
@testable import RainyAudio
@testable import RainyKit
@testable import RainyModel

/// The picture on the lock screen, from the player to the system.
@Suite(.ownDirectory)
@MainActor
struct LockScreenTests {
    private let rainy: FakeRainy
    private let center = FakeCenter()
    private let engine = StubEngine()

    init() async throws { rainy = try await FakeRainy() }

    /// Asks for covers as the app does.
    private func session(placeholder: @escaping AccountSession.Placeholder) throws -> AccountSession {
        let client = APIClient(try rainy.credential())
        let open = TestDirectory.openStore
        let store = Task { [directory = TestDirectory.url] in await open(directory) }
        let source = CoverSource(client: client, store: store)
        return AccountSession(
            client, in: MemoryCredentials(), directory: TestDirectory.url,
            archive: TestDirectory.archive(in: TestDirectory.url), openStore: { _ in await store.value },
            engine: engine,
            controls: SystemMediaControls(
                center: center, loadCover: { try? await source.picture($0, size: $1) }, placeholder: placeholder
            )
        )
    }

    private func song(cover: String = "") -> Track {
        var song = FakeRainy.tracks[0]
        (song.album, song.coverArt) = ("Album", cover)
        return song
    }

    @Test func whatPlaysSaysWhatStandsIn() async throws {
        var asked: [QueueEntry] = []
        let session = try session {
            asked.append($0)
            return picture(width: 6)
        }
        await session.restoring.value
        let segment = TrackSegment(position: 1, startMs: 0, endMs: 1000, title: "Inside")
        let entries = [
            QueueEntry(song()), QueueEntry(segment, of: song()),
            QueueEntry(RadioStation(id: "r", name: "Station", streamUrl: "http://127.0.0.1/none")),
        ]
        session.player.play(entries)
        #expect(center.artwork?.bounds.width == 6)
        session.player.next()
        #expect(center.last[MPMediaItemPropertyTitle] as? String == "Inside")
        session.player.next()
        #expect(asked == entries)
        await session.close()
    }

    @Test func aCoverTakesTheirPlaceOnceTheServerHasIt() async throws {
        let session = try session { _ in picture(width: 6) }
        await session.restoring.value
        session.player.play([song(cover: "c1")])
        try await until("what stands in") { center.artwork?.bounds.width == 6 }
        #expect(rainy.count("GET /api/cover/c1") == 1)

        let file = try #require(pictureFile(width: 16))
        rainy.change { [file] in $0.music.pictures = ["c1": file] }
        engine.report(.playing(at: 0))
        try await until("the cover") { center.artwork?.bounds.width == 16 }
        await session.close()
    }

    @Test func theListenerWantsNoPictures() async throws {
        let standIn = StandIn(width: 6)
        let session = try session { _ in standIn.picture }
        await session.restoring.value
        session.player.play([song()])
        #expect(center.artwork != nil)
        standIn.width = nil
        session.placeholdersChanged()
        #expect(center.artwork == nil)
        #expect(center.last[MPMediaItemPropertyTitle] as? String == "Song 1")
        await session.close()
    }
}
