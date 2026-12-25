import Foundation
import RainyAPI
import RainyModel
import Testing

/// Talks to a real server with music, when the environment names one. Everything it changes is put back, but the
/// account needs no value: use one made for tests.
@Suite(.enabled(if: LiveServer.fromEnvironment != nil), .serialized)
struct LiveServerTests {
    @Test func signingInAndOut() async throws {
        let live = try #require(LiveServer.fromEnvironment)
        let server = try await RainyServer.find(at: ServerAddress(live.url))
        await #expect(throws: SignInError.wrongCredentials) {
            try await server.signIn(username: live.username, password: live.password + "-wrong")
        }
        let client = APIClient(try await live.signIn())
        #expect(try await client.send(.me).id == client.credential.userId)
        #expect(try await client.send(.status).user?.id == client.credential.userId)

        try await client.send(.logout)
        let error = await #expect(throws: APIError.self) { try await client.send(.me) }
        #expect(error?.isSignedOut == true)
    }

    @Test func browsing() async throws {
        try await withClient { client in
            #expect(try await client.send(.home()).stats?.tracks ?? 0 > 0)

            let album = try #require(try await client.send(.albums(limit: 1)).items.first)
            #expect(try await client.send(.album(album.id)).album.name == album.name)
            let random = AlbumQuery(sort: .random, seed: 5)
            #expect(try await client.send(.albums(random)) == client.send(.albums(random)))

            let artist = try #require(try await client.send(.artists(limit: 1)).items.first)
            #expect(try await client.send(.artist(artist.id)).artist.name == artist.name)
            #expect(try await !client.send(.artistIndex()).isEmpty)

            let tracks = try await client.send(.tracks(TrackQuery(sort: .title), limit: 5)).items
            let track = try #require(tracks.last)
            #expect(try await client.send(.track(track.id)).id == track.id)
            let reversed = tracks.reversed().map(\.id)
            #expect(try await client.send(.tracks(ids: reversed)).items.map(\.id) == reversed)
            #expect(try await client.send(.tracks(ids: [])).items.isEmpty)

            #expect(try await client.send(.search(track.title)).tracks.contains { $0.id == track.id })
            _ = try await client.send(.search("100% & more + ; #"))
            _ = try await client.send(.genres)
            _ = try await client.send(.starred)
            _ = try await client.send(.programs)
            _ = try await client.send(.radios)
            #expect(try await client.send(.randomTracks(size: 2)).count <= 2)
        }
    }

    @Test func listening() async throws {
        try await withClient { client in
            _ = try await client.send(.recentTracks())
            _ = try await client.send(.listeningHistory())
            #expect(try await client.send(.listeningReport()).clock.count == 7)
            #expect(try await !client.send(.dailyMix()).date.isEmpty)
            #expect(try await !client.send(.weeklyMix()).week.isEmpty)
            _ = try await client.send(.songPicks)
            let seeds = try await client.send(.randomTracks(size: 1)).map(\.id)
            #expect(try await !client.send(.mix(seeds: seeds)).contains { seeds.contains($0.id) })
        }
    }

    @Test func starsRatingsAndBookmarks() async throws {
        try await withClient { client in
            let track = try await anyTrack(client)
            try await client.send(.star([track.id], !track.isStarred))
            #expect(try await client.send(.track(track.id)).isStarred == !track.isStarred)
            try await client.send(.star([track.id], track.isStarred))

            try await client.send(.rate(track.id, 3))
            #expect(try await client.send(.track(track.id)).rating == 3)
            try await client.send(.rate(track.id, track.rating))

            let old = try await client.send(.bookmarks(of: [track.id])).first
            #expect(try await client.send(.setBookmark(track.id, positionMs: 12_345)).positionMs == 12_345)
            #expect(try await client.send(.bookmarks(of: [track.id])).map(\.positionMs) == [12_345])
            if let old {
                _ = try await client.send(.setBookmark(track.id, positionMs: old.positionMs))
            } else {
                try await client.send(.removeBookmark(track.id))
                #expect(try await client.send(.bookmarks(of: [track.id])).isEmpty)
            }
        }
    }

    @Test func playlists() async throws {
        try await withClient { client in
            let tracks = try await client.send(.tracks(limit: 2)).items.map(\.id)
            let first = try #require(tracks.first), last = try #require(tracks.last)
            let playlist = try await client.send(.createPlaylist(name: "Test + 1", comment: "雨", tracks: [first])).id
            do {
                #expect(try await client.send(.playlists).contains { $0.id == playlist })
                #expect(try await client.send(.updatePlaylist(playlist, name: "Test 2")).comment == "雨")
                #expect(try await client.send(.addTracks([last, first], to: playlist)).songCount == 3)
                #expect(try await client.send(.removeTracks(at: [0], from: playlist)).songCount == 2)
                #expect(try await client.send(.playlist(playlist)).tracks.map(\.id) == [last, first])
                _ = try await client.send(.setTracks([first], of: playlist))
                let detail = try await client.send(.playlist(playlist))
                #expect(detail.playlist.name == "Test 2")
                #expect(detail.tracks.map(\.id) == [first])
                #expect(!detail.readonly)
            } catch {
                Issue.record(error)
            }
            try await client.send(.deletePlaylist(playlist))
            #expect(try await !client.send(.playlists).contains { $0.id == playlist })
        }
    }

    @Test func queue() async throws {
        try await withClient { client in
            let old = try await client.send(.queue)
            let track = try await anyTrack(client).id
            try await client.send(.saveQueue(ServerQueueUpdate(
                trackIds: [track, track], segments: [0, 0], currentId: track, currentIndex: 1, positionMs: 1500
            )))
            let saved = try await client.send(.queue)
            #expect(saved.trackIds == [track, track])
            #expect(saved.currentIndex == 1)
            #expect(saved.positionMs == 1500)
            try await client.send(.saveQueue(ServerQueueUpdate(
                trackIds: old.trackIds,
                segments: old.segments,
                currentId: old.currentId,
                currentIndex: old.currentIndex,
                positionMs: old.positionMs
            )))
            #expect(try await client.send(.queue).trackIds == old.trackIds)
        }
    }

    @Test func media() async throws {
        try await withClient { client in
            let track = try await anyTrack(client)
            _ = try await client.send(.lyrics(of: track.id))
            _ = try await client.send(.segments(of: track.id))
            #expect(try await client.send(.loudness(of: track.id)).peak > 0)

            let start = try await play(client.streamURL(for: track.id), of: client, range: "bytes=0-99")
            #expect(start.status == 206)
            #expect(start.data.count == 100)
            let transcode = try await play(client.streamURL(for: track.id, as: .mp3, bitrate: 128, from: 1), of: client)
            #expect(transcode.status == 200)
            #expect(transcode.type == "audio/mpeg")
            #expect(!transcode.data.isEmpty)

            if let album = try await client.send(.albums()).items.first(where: { !$0.coverArt.isEmpty }) {
                #expect(try await !client.cover(album.coverArt, size: 128).isEmpty)
            }
            let file = URL.temporaryDirectory.appending(path: "RainyTests-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: file) }
            if try await client.send(.status).mayDownload {
                let size = try await client.download(
                    track.id, to: PartialFile(url: file), size: track.size, usesCellular: true
                )
                #expect(size == track.size)
            } else {
                await #expect(throws: DownloadError.self) {
                    try await client.download(
                        track.id, to: PartialFile(url: file), size: track.size, usesCellular: true
                    )
                }
            }
        }
    }

    @Test(.timeLimit(.minutes(1))) func events() async throws {
        try await withClient { client in
            let track = try await anyTrack(client).id
            let player = "Test \(UUID())"
            var isAnnounced = false
            for await event in client.events() {
                guard case .nowPlaying(let entries) = event else { continue }
                if entries.contains(where: { $0.trackId == track && $0.player == player }) { break }
                // The first event proves the connection; this makes the second.
                #expect(!isAnnounced)
                try await client.send(.nowPlaying(track, player: player))
                isAnnounced = true
            }
        }
    }

    private func withClient(_ body: (APIClient) async throws -> Void) async throws {
        let client = APIClient(try await #require(LiveServer.fromEnvironment).signIn())
        do {
            try await body(client)
        } catch {
            Issue.record(error)
        }
        try await client.send(.logout)
    }

    private func anyTrack(_ client: APIClient) async throws -> Track {
        try #require(try await client.send(.tracks(TrackQuery(sort: .duration), limit: 1)).items.first)
    }

    /// Asks the way a system player does: with the cookie, not the header.
    private func play(
        _ url: URL,
        of client: APIClient,
        range: String? = nil
    ) async throws -> (status: Int, type: String?, data: Data) {
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.allHTTPHeaderFields = HTTPCookie.requestHeaderFields(with: client.playbackCookies)
        request.setValue(range, forHTTPHeaderField: "Range")
        let (data, response) = try await URLSession.shared.data(for: request)
        let answer = try #require(response as? HTTPURLResponse)
        return (answer.statusCode, answer.mimeType, data)
    }
}

private struct LiveServer {
    let url: String
    let username: String
    let password: String

    static let fromEnvironment: LiveServer? = {
        let environment = ProcessInfo.processInfo.environment
        guard let url = environment["RAINY_TEST_URL"], let username = environment["RAINY_TEST_USERNAME"],
              let password = environment["RAINY_TEST_PASSWORD"]
        else { return nil }
        return LiveServer(url: url, username: username, password: password)
    }()

    func signIn() async throws -> Credential {
        try await RainyServer.find(at: ServerAddress(url)).signIn(username: username, password: password)
    }
}
