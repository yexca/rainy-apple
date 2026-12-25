import Foundation
import RainyAPI
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyStore

/// The downloads of one run of the app, with a time and a disk of their own. The next run finds what this one left.
@MainActor
final class DownloadRun {
    let time: ManualTime
    let store: Task<AccountStore, Never>
    let outbox: Outbox
    let downloads: Downloads
    /// Nil for as much as anybody wants.
    var freeByteCount: Int64?
    private(set) var isSignedOut = false

    init(
        _ rainy: FakeRainy, time: ManualTime = ManualTime(), token: String? = "synthetic",
        canPlay: @escaping @MainActor (Track) -> Bool = { _ in true }
    ) throws {
        self.time = time
        let client = APIClient(try rainy.credential(token: token))
        let open = TestDirectory.openStore
        let store = Task { [directory = TestDirectory.url] in await open(directory) }
        self.store = store
        let outbox = Outbox(client, store: store, now: { time.now }, sleep: time.sleep)
        self.outbox = outbox
        weak var run: DownloadRun?
        downloads = Downloads(
            client, store: store, outbox: outbox, canPlay: canPlay, freeByteCount: { _ in run?.freeByteCount },
            now: { time.now }, sleep: time.sleep
        )
        run = self
        downloads.onSignedOut = { [weak self] in self?.isSignedOut = true }
        outbox.onAnswer = { [weak self] change, _ in
            if case .star = change { self?.downloads.favoritesChanged() }
        }
    }

    /// Returns when it knows what is there and what the account may do.
    func start() async throws {
        await downloads.open()
        try await until { downloads.isReady && downloads.mayDownload != nil && downloads.isIdle }
    }

    func end() async {
        await downloads.close()
        await outbox.stop()
        await store.value.close()
    }

    /// Everything is here.
    func finish(sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await until("the downloads", { downloads.isDone }, sourceLocation: sourceLocation)
        #expect(downloads.pause == nil, sourceLocation: sourceLocation)
        // The database and the files come after what is shown.
        #expect(await downloads.write { _ in }.value, sourceLocation: sourceLocation)
    }

    /// Lets time pass, so that everything is tried again, until something is true.
    func tryAgain(
        until condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        try await RainyKitTests.until("another try", {
            if !condition() { time.pass(300) }
            return condition()
        }, sourceLocation: sourceLocation)
    }

    /// Whether it waits for time to pass before it asks the server again.
    var isPausing: Bool { downloads.pause == .noAnswer && downloads.running.isEmpty && time.sleeperCount > 0 }

    func state(_ id: Track.ID) -> SongDownload.State? { downloads.song(id)?.state }

    func content(_ id: Track.ID) -> Data? { downloads.file(of: id).flatMap { try? Data(contentsOf: $0) } }

    /// What is in the directory of the downloads.
    var fileNames: [String] {
        let directory = TestDirectory.url.appending(path: "downloads").path()
        return (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
    }
}

extension Downloads {
    /// Nobody asks the server for anything small.
    var isIdle: Bool { checkWork == nil && detailWork == nil && loudnessWork == nil }
    /// Nothing is left to do.
    var isDone: Bool {
        isIdle && checks.isEmpty && running.isEmpty && waitingCount == 0 && withoutDetails.isEmpty
            && collections.allSatisfy { $0.state != .running }
    }
}

extension FakeRainy {
    /// An album with songs of this server.
    static func album(_ id: Album.ID, _ ids: [Track.ID], _ change: (inout Track) -> Void = { _ in }) -> SharedAlbum {
        var album = Album(id: id)
        album.name = "Album \(id)"
        let tracks = ids.map { trackId in
            var track = Track(id: trackId)
            (track.title, track.albumId, track.suffix, track.duration) = ("Song \(trackId)", id, "wav", 2)
            (track.codec, track.size) = ("wav/pcm", fileSize)
            change(&track)
            return track
        }
        return SharedAlbum(album: album, tracks: tracks)
    }

    /// The `Range` headers of a track's downloads, "" for one without.
    func ranges(of track: Track.ID) -> [String] {
        server.requests.filter { $0.path == "/api/download/\(track)" }.map { $0.headers["range"] ?? "" }
    }
}
