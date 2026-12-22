import Foundation
@testable import RainyAPI
import RainyModel
import Testing

/// What goes over the wire, as the server's contract has it.
struct EndpointTests {
    @Test func specialCharactersStayInTheirPlace() throws {
        #expect(try url(.album("a/b?c#d e%20+é")) == "/api/albums/a%2Fb%3Fc%23d%20e%2520%2B%C3%A9")
        #expect(try url(.search("Rain & Shine + 1=2; 雨", artists: 1, albums: 2, tracks: 3))
            == "/api/search?q=Rain%20%26%20Shine%20%2B%201%3D2%3B%20%E9%9B%A8&artists=1&albums=2&tracks=3")
    }

    @Test func listsNameOnlyWhatIsAskedFor() throws {
        #expect(try url(.albums()) == "/api/albums?q=&offset=0&limit=50")
        let query = AlbumQuery(sort: .random, seed: 7, artistId: "ar1", fromYear: 1990, starred: true, programs: .only)
        #expect(try url(.albums(query, offset: 100, limit: 25)) == "/api/albums?q=&sort=random&seed=7&artistId=ar1"
            + "&fromYear=1990&starred=true&programs=only&offset=100&limit=25")
        #expect(try url(.artistIndex(ArtistQuery(order: .descending, all: true)))
            == "/api/artists/index?q=&order=desc&all=true")
    }

    /// Without the parameter the server would answer with the whole library.
    @Test func noIdsAreNotEveryId() throws {
        #expect(try url(.tracks(ids: [])) == "/api/tracks?ids=&limit=0")
        #expect(try url(.tracks(ids: ["t1", "t2"])) == "/api/tracks?ids=t1%2Ct2&limit=2")
        #expect(try url(.bookmarks(of: [])) == "/api/bookmarks?trackIds=")
    }

    @Test func timesAreMilliseconds() throws {
        let from = Date(millisecondsSince1970: 1_766_300_000_000)
        #expect(try url(.listeningHistory(from: from, to: from + 1))
            == "/api/listening/history?from=1766300000000&to=1766300001000&offset=0&limit=50")
        let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        #expect(try url(.dailyMix(timeZone: zone)) == "/api/recommend/daily?tz=Asia%2FTokyo")
    }

    @Test func plays() throws {
        try expect(.nowPlaying("t1", player: "Rainy"), sends: "POST", to: "/api/scrobble", [
            "trackId": "t1", "submission": false, "player": "Rainy",
        ])
        let start = Date(millisecondsSince1970: 1_766_300_000_123)
        try expect(.scrobble("t1", startedAt: start, player: "Rainy"), sends: "POST", to: "/api/scrobble", [
            "trackId": "t1", "submission": true, "time": 1_766_300_000_123, "player": "Rainy",
        ])
    }

    @Test func starsAndRatings() throws {
        try expect(.star([Album.ID("al1"), "al2"], true), sends: "POST", to: "/api/star", [
            "type": "album", "ids": ["al1", "al2"], "starred": true,
        ])
        try expect(.rate(Artist.ID("ar1"), 4), sends: "POST", to: "/api/rating", [
            "type": "artist", "id": "ar1", "rating": 4,
        ])
    }

    @Test func bookmarks() throws {
        try expect(.setBookmark("t1", positionMs: 61_000), sends: "PUT", to: "/api/bookmarks/t1", [
            "positionMs": 61_000,
        ])
        try expect(.removeBookmark("t1"), sends: "DELETE", to: "/api/bookmarks/t1", nil)
    }

    @Test func playlists() throws {
        try expect(.createPlaylist(name: "Rain", tracks: ["t1"]), sends: "POST", to: "/api/playlists", [
            "name": "Rain", "comment": "", "public": false, "trackIds": ["t1"],
        ])
        try expect(.updatePlaylist("p1", isPublic: true), sends: "PUT", to: "/api/playlists/p1", ["public": true])
        try expect(.addTracks(["t1"], to: "p1"), sends: "POST", to: "/api/playlists/p1/tracks", ["trackIds": ["t1"]])
        try expect(.setTracks(["t2"], of: "p1"), sends: "PUT", to: "/api/playlists/p1/tracks", ["trackIds": ["t2"]])
        try expect(.removeTracks(at: [0, 2], from: "p1"), sends: "DELETE", to: "/api/playlists/p1/tracks", [
            "positions": [0, 2],
        ])
        try expect(.deletePlaylist("p1"), sends: "DELETE", to: "/api/playlists/p1", nil)
    }

    @Test func mixes() throws {
        try expect(.mix(seeds: ["t1"], excluding: ["t2"], limit: 5), sends: "POST", to: "/api/recommend/mix", [
            "seeds": ["t1"], "exclude": ["t2"], "limit": 5,
        ])
    }

    private let address = try! ServerAddress("https://music.example.com")

    private func url<Response>(_ endpoint: Endpoint<Response>) throws -> String {
        let request = try endpoint.request(to: address, token: nil)
        #expect(request.httpMethod == "GET")
        return try path(of: request)
    }

    private func expect<Response>(
        _ endpoint: Endpoint<Response>,
        sends method: String,
        to path: String,
        _ body: NSDictionary?,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let request = try endpoint.request(to: address, token: nil)
        #expect(request.httpMethod == method, sourceLocation: sourceLocation)
        #expect(try self.path(of: request) == path, sourceLocation: sourceLocation)
        let sent = try request.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? NSDictionary }
        #expect(sent == body, sourceLocation: sourceLocation)
    }

    private func path(of request: URLRequest) throws -> String {
        try #require(request.url).absoluteString.replacing("https://music.example.com", with: "")
    }
}
