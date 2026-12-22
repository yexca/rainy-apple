import Foundation
import LoopbackServer
import RainyAPI
import RainyModel
import Testing

struct MediaTests {
    @Test func streams() throws {
        let client = APIClient(try credential(at: URL(string: "https://music.example.com")!))
        #expect(client.streamURL(for: "t/1").absoluteString
            == "https://music.example.com/api/stream/t%2F1?format=raw")
        #expect(client.streamURL(for: "t1", as: .aac, bitrate: 256).absoluteString
            == "https://music.example.com/api/stream/t1?format=aac&bitrate=256")
        #expect(client.streamURL(for: "t1", as: .mp3, bitrate: 320, from: 61.23456).absoluteString
            == "https://music.example.com/api/stream/t1?format=mp3&bitrate=320&offset=61.235")
    }

    @Test(arguments: [
        ("https://music.example.com", "music.example.com", true),
        ("http://192.168.1.5:7650", "192.168.1.5", false),
        ("http://[fd00::1]:7650", "fd00::1", false),
    ])
    func theCookieIsForTheServerOnly(url: String, domain: String, isSecure: Bool) throws {
        let client = APIClient(try credential(at: URL(string: url)!))
        let cookie = try #require(client.playbackCookies.first)
        #expect(cookie.name == "rainy_session")
        #expect(cookie.value == "test-token")
        #expect(cookie.domain == domain)
        #expect(cookie.path == "/")
        #expect(cookie.isSecure == isSecure)
        #expect(cookie.isSessionOnly)
    }

    @Test func aDemoHasNoCookie() throws {
        let client = APIClient(try credential(at: URL(string: "https://music.example.com")!, token: nil))
        #expect(client.playbackCookies.isEmpty)
    }

    @Test func aDownloadCarriesTheSession() throws {
        let client = APIClient(try credential(at: URL(string: "https://music.example.com")!))
        let request = client.downloadRequest(for: "t1")
        #expect(request.url?.absoluteString == "https://music.example.com/api/download/t1")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token")
    }

    @Test(arguments: [(1, 64), (64, 64), (65, 128), (600, 1024), (1025, 2048), (5000, 2048)])
    func coverSizesAreTheServers(size: Int, asked: Int) throws {
        let client = APIClient(try credential(at: URL(string: "https://music.example.com")!))
        #expect(client.coverURL("al-1_x", size: size).absoluteString
            == "https://music.example.com/api/cover/al-1_x?size=\(asked)")
    }

    @Test func aPictureIsLoadedOnce() async throws {
        let server = try await pictures(cacheControl: "private, max-age=31536000, immutable")
        let client = try client(of: server, coverCache: memoryCache())
        for size in [500, 512] { #expect(try await client.cover("al-1_x", size: size) == Data("picture".utf8)) }
        #expect(server.requests.count == 1)
        #expect(server.requests.first?.headers["authorization"] == "Bearer test-token")
    }

    @Test func aPictureThatCanChangeIsNotKept() async throws {
        let server = try await pictures(cacheControl: "private, no-cache")
        let client = try client(of: server, coverCache: memoryCache())
        for _ in 1...2 { _ = try await client.cover("al-1", size: 512) }
        #expect(server.requests.count == 2)
    }

    @Test func aPageIsNoPicture() async throws {
        let server = try await LoopbackServer { _, reply in
            try await reply.send(headers: ["Content-Type": "text/html"], body: portalPage)
        }
        let client = try client(of: server)
        await #expect(throws: APIError.invalidAnswer) { try await client.cover("al-1_x", size: 512) }
    }

    private func pictures(cacheControl: String) async throws -> LoopbackServer {
        try await LoopbackServer { _, reply in
            let headers = ["Content-Type": "image/jpeg", "Cache-Control": cacheControl]
            try await reply.send(headers: headers, body: Data("picture".utf8))
        }
    }

    private func memoryCache() -> URLCache { URLCache(memoryCapacity: 1_000_000, diskCapacity: 0) }
}
