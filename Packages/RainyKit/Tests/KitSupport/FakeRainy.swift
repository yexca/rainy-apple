import Foundation
import LoopbackServer
import RainyAPI
import Synchronization
@testable import RainyModel

/// A Rainy server with one account and songs of silence.
final class FakeRainy: Sendable {
    typealias Handler = @Sendable (LoopbackServer.Request, LoopbackServer.Reply) async throws -> Bool

    struct Play: Equatable, Codable {
        var trackId: Track.ID
        var playedAt: Int64
        var client: String
    }

    struct Queue: Equatable, Codable {
        var trackIds: [Track.ID] = []
        var segments: [Int] = []
        var currentId: Track.ID?
        var currentIndex: Int?
        var positionMs: Int64 = 0
    }

    /// A playlist of the server. Its owner is the account, unless it is `readonly`.
    struct SharedList: Equatable {
        var id: Playlist.ID
        var name: String
        var comment = ""
        var isPublic = false
        var readonly = false
        var trackIds: [Track.ID] = []
        /// Changes with every request that changes the list. A test that changes it by itself has to set this, too.
        var updatedAt = Date(millisecondsSince1970: 1_700_000_000_000)
    }

    /// An album or a show. A play the server takes counts for its tracks.
    struct SharedAlbum: Equatable {
        var album: Album
        var tracks: [Track]
    }

    struct State {
        /// False once somebody signed out.
        var knowsSession = true
        var queue = Queue()
        var bookmarks: [Track.ID: Int64] = [:]
        /// When a bookmark was set, in milliseconds. The server's clock is right.
        var bookmarkDates: [Track.ID: Int64] = [:]
        /// What is starred, as in `album/a1`.
        var stars: Set<String> = []
        /// Ids of what is not in the library any more.
        var gone: Set<String> = []
        var plays: [Play] = []
        var playlists: [SharedList] = []
        var artists: [Artist] = []
        var albums: [SharedAlbum] = []
        /// Songs without an album.
        var songs = FakeRainy.tracks
        /// Tracks whose file is gone.
        var missing: Set<Track.ID> = []
        var music = Music()
        /// What is answered at a path, as in `/api/home`, before anything else.
        var answers: [String: String] = [:]
        /// Has the first say. Returns whether it answered.
        var intercept: Handler?
        fileprivate var listeners: [UUID: AsyncStream<String>.Continuation] = [:]
    }

    static let tracks = (1...4).map { number in
        var track = Track(id: EntityID("t\(number)"))
        track.title = "Song \(number)"
        track.duration = 2
        track.suffix = "wav"
        track.codec = "wav/pcm"
        track.bitrate = 128
        return track
    }

    let server: LoopbackServer
    private let state: Store

    /// What both the server's handler and this object hold on to.
    final class Store: Sendable {
        let now = Mutex(State())
    }

    init() async throws {
        let state = Store()
        self.state = state
        server = try await LoopbackServer { try await Self.answer($0, $1, state) }
    }

    var now: State { state.now.withLock { $0 } }
    func change(_ change: @Sendable (inout State) -> Void) { state.now.withLock { change(&$0) } }

    /// `POST /api/scrobble` and the like, in order.
    var requests: [String] { server.requests.map { "\($0.method) \($0.path)" } }
    func count(_ request: String) -> Int { requests.count { $0 == request } }

    func credential(id: UUID = UUID(), token: String? = "synthetic") throws -> Credential {
        Credential(
            id: id, address: try ServerAddress(server.url.absoluteString), userId: "u1", username: "listener",
            token: token.map(SessionToken.init)
        )
    }

    // MARK: Events

    var listenerCount: Int { now.listeners.count }

    func announce(_ event: String, _ data: String) {
        for listener in now.listeners.values { listener.yield("event: \(event)\ndata: \(data)\n\n") }
    }

    func closeEventStreams() {
        for listener in now.listeners.values { listener.finish() }
    }

    // MARK: Answers

    private static func answer(
        _ request: LoopbackServer.Request, _ reply: LoopbackServer.Reply, _ state: Store
    ) async throws {
        if let intercept = state.now.withLock({ $0.intercept }), try await intercept(request, reply) { return }
        guard state.now.withLock({ $0.knowsSession }) else {
            return try await reply.send(401, json: #"{"error":{"code":"unauthorized","message":""}}"#)
        }
        if request.method == "GET", let answer = state.now.withLock({ $0.answers[request.path] }) {
            return try await reply.send(json: answer)
        }
        let path = request.path.split(separator: "/").dropFirst().map(String.init)
        switch (request.method, path.first) {
        case ("GET", "me"): try await reply.send(json: #"{"id":"u1","username":"listener"}"#)
        case ("POST", "auth"):
            state.now.withLock { $0.knowsSession = false }
            try await reply.send(204)
        case ("GET", "queue"): try await reply.send(json: queue(state.now.withLock { $0.queue }))
        case ("PUT", "queue"):
            let queue = try JSONDecoder().decode(Queue.self, from: request.body)
            state.now.withLock { $0.queue = queue }
            try await reply.send(204)
        case ("POST", "scrobble"):
            guard try record(request.body, in: state) else { return try await notFound(reply) }
            try await reply.send(204)
        case ("POST", "star"):
            guard try star(request.body, in: state) else { return try await notFound(reply) }
            try await reply.send(204)
        case ("GET", "listening"):
            let range = (Int64(request.query["from"] ?? "") ?? 0)..<(Int64(request.query["to"] ?? "") ?? .max)
            let plays = state.now.withLock { $0.plays.filter { range.contains($0.playedAt) } }
            try await reply.send(json: #"{"items":\#(json(plays)),"total":\#(plays.count)}"#)
        case ("GET", "bookmarks"):
            let ids = (request.query["trackIds"] ?? "").split(separator: ",").map { Track.ID(String($0)) }
            let (bookmarks, dates) = state.now.withLock { ($0.bookmarks, $0.bookmarkDates) }
            let found = ids.compactMap { id in bookmarks[id].map { bookmark(of: id, at: $0, updatedAt: dates[id]) } }
            try await reply.send(json: "[\(found.joined(separator: ","))]")
        case (_, "bookmarks") where state.now.withLock({ $0.gone.contains(path[1]) }): try await notFound(reply)
        case ("PUT", "bookmarks"):
            let position = try JSONDecoder().decode([String: Int64].self, from: request.body)["positionMs"] ?? 0
            state.now.withLock {
                $0.bookmarks[Track.ID(path[1])] = position
                $0.bookmarkDates[Track.ID(path[1])] = Date.now.millisecondsSince1970
            }
            try await reply.send(json: bookmark(of: Track.ID(path[1]), at: position))
        case ("DELETE", "bookmarks"):
            state.now.withLock { $0.bookmarks[Track.ID(path[1])] = nil }
            try await reply.send(204)
        case ("GET", "artists"):
            let artists = state.now.withLock { $0.artists }
            try await reply.send(json: page(sorted(artists, for: request), for: request))
        case ("GET", "albums"):
            let (albums, plays) = state.now.withLock { ($0.albums, $0.plays) }
            guard path.count == 2, let album = albums.first(where: { $0.album.id.rawValue == path[1] }) else {
                return try await notFound(reply)
            }
            var visible = album
            visible.tracks = state.now.withLock { $0.tracks(album.tracks.map(\.id)) }
            try await reply.send(json: detail(of: visible, after: plays))
        case (_, "playlists"): try await answerPlaylists(request, path.dropFirst(), reply, state)
        case ("GET", "stream"):
            try await reply.send(file: Self.file(of: Track.ID(path[1])), type: "audio/wav", for: request)
        case ("GET", "events"): try await streamEvents(to: reply, state)
        case ("GET", _): try await answerAboutMusic(request, path, reply, state)
        default: try await notFound(reply)
        }
    }

    static func notFound(_ reply: LoopbackServer.Reply) async throws {
        try await reply.send(404, json: #"{"error":{"code":"not_found","message":""}}"#)
    }

    /// As Rainy, it changes what it is told to and does not ask whether the list is still the one the client saw.
    private static func answerPlaylists(
        _ request: LoopbackServer.Request, _ path: ArraySlice<String>, _ reply: LoopbackServer.Reply, _ state: Store
    ) async throws {
        struct Change: Decodable {
            var name: String?
            var comment: String?
            var `public`: Bool?
            var trackIds: [Track.ID]?
            var positions: [Int]?
        }
        guard let id = path.first else {
            return try await reply.send(json: json(state.now.withLock { $0.playlists }.map(\.playlist)))
        }
        guard var list = state.now.withLock({ $0.playlists.first { $0.id.rawValue == id } }) else {
            return try await notFound(reply)
        }
        if request.method == "GET" {
            return try await reply.send(json: detail(of: list, state.now.withLock { $0.tracks(list.trackIds) }))
        }
        guard !list.readonly else {
            return try await reply.send(403, json: #"{"error":{"code":"forbidden","message":""}}"#)
        }
        if request.method == "DELETE", path.count == 1 {
            state.now.withLock { $0.playlists.removeAll { $0.id == list.id } }
            return try await reply.send(204)
        }
        let change = try JSONDecoder().decode(Change.self, from: request.body)
        switch request.method {
        case "PUT":
            list.name = change.name ?? list.name
            list.comment = change.comment ?? list.comment
            list.isPublic = change.public ?? list.isPublic
            list.trackIds = change.trackIds ?? list.trackIds
        case "POST": list.trackIds += change.trackIds ?? []
        default: for position in Set(change.positions ?? []).sorted(by: >) { list.trackIds.remove(at: position) }
        }
        list.updatedAt += 1
        let changed = list
        state.now.withLock { state in
            if let index = state.playlists.firstIndex(where: { $0.id == changed.id }) {
                state.playlists[index] = changed
            }
        }
        try await reply.send(json: json(changed.playlist))
    }

    /// By the number of albums or by name, whatever else is asked for.
    private static func sorted(_ artists: [Artist], for request: LoopbackServer.Request) -> [Artist] {
        let text = (request.query["q"] ?? "").lowercased()
        let found = artists.filter { text.isEmpty || $0.name.lowercased().contains(text) }
        let sorted = found.sorted {
            request.query["sort"] == "albumCount" ? $0.albumCount < $1.albumCount : $0.name < $1.name
        }
        return request.query["order"] == "desc" ? sorted.reversed() : sorted
    }

    static func page(_ items: [some Encodable], for request: LoopbackServer.Request) throws -> String {
        let offset = Int(request.query["offset"] ?? "") ?? 0
        let limit = Int(request.query["limit"] ?? "") ?? 50
        return #"{"items":\#(try json(Array(items.dropFirst(offset).prefix(limit)))),"total":\#(items.count)}"#
    }

    private static func detail(of list: SharedList, _ tracks: [Track]) throws -> String {
        let playlist = try JSONSerialization.jsonObject(with: JSONEncoder().encode(list.playlist))
        var answer = playlist as? [String: Any] ?? [:]
        answer["tracks"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(tracks))
        answer["readonly"] = list.readonly
        return String(decoding: try JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
    }

    private static func detail(of album: SharedAlbum, after plays: [Play]) throws -> String {
        let tracks = album.tracks.map { track in
            var track = track
            track.playCount += plays.count { $0.trackId == track.id }
            return track
        }
        var answer = try JSONSerialization.jsonObject(with: JSONEncoder().encode(album.album)) as? [String: Any] ?? [:]
        answer["tracks"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(tracks))
        return String(decoding: try JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
    }

    private static func queue(_ queue: Queue) throws -> String {
        let known = queue.trackIds.compactMap { id in tracks.first { $0.id == id } }
        var answer = try JSONSerialization.jsonObject(with: JSONEncoder().encode(queue)) as? [String: Any] ?? [:]
        answer["changedBy"] = "web"
        answer["tracks"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(known))
        return String(decoding: try JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
    }

    private static func bookmark(of track: Track.ID, at position: Int64, updatedAt date: Int64? = nil) -> String {
        #"{"trackId":"\#(track.rawValue)","positionMs":\#(position),"updatedAt":\#(date ?? 0)}"#
    }

    /// Returns false when one of the items is gone. The server changes none of them then.
    private static func star(_ body: Data, in state: Store) throws -> Bool {
        struct Star: Decodable {
            var type: String
            var ids: [String]
            var starred: Bool
        }
        let star = try JSONDecoder().decode(Star.self, from: body)
        return state.now.withLock { state in
            guard state.gone.isDisjoint(with: star.ids) else { return false }
            let items = Set(star.ids.map { "\(star.type)/\($0)" })
            if star.starred { state.stars.formUnion(items) } else { state.stars.subtract(items) }
            return true
        }
    }

    /// Returns false when the track is gone.
    private static func record(_ body: Data, in state: Store) throws -> Bool {
        struct Scrobble: Decodable {
            var trackId: Track.ID
            var submission: Bool
            var time: Int64?
            var player: String
        }
        let scrobble = try JSONDecoder().decode(Scrobble.self, from: body)
        guard !state.now.withLock({ $0.gone.contains(scrobble.trackId.rawValue) }) else { return false }
        guard scrobble.submission else { return true }
        let play = Play(trackId: scrobble.trackId, playedAt: scrobble.time ?? 0, client: scrobble.player)
        state.now.withLock { $0.plays.append(play) }
        return true
    }

    private static func streamEvents(to reply: LoopbackServer.Reply, _ state: Store) async throws {
        let (events, listener) = AsyncStream<String>.makeStream()
        let id = UUID()
        try await reply.begin(headers: ["Content-Type": "text/event-stream"])
        state.now.withLock { $0.listeners[id] = listener }
        defer { state.now.withLock { $0.listeners[id] = nil } }
        // Rainy, too, begins with who is listening. Without a first byte the client does not even see the answer.
        listener.yield("event: nowPlaying\ndata: []\n\n")
        for await event in events { try await reply.write(Data(event.utf8)) }
    }

    static func json(_ value: some Encodable) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }
}

extension FakeRainy.SharedList {
    var playlist: Playlist {
        Playlist(
            id: id, name: name, comment: comment, ownerId: readonly ? "u2" : "u1", public: isPublic,
            songCount: trackIds.count, updatedAt: updatedAt
        )
    }
}
