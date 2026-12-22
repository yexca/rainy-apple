import Foundation
import LoopbackServer
import RainyAPI
import RainyModel
import Synchronization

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

    struct State {
        /// False once somebody signed out.
        var knowsSession = true
        var queue = Queue()
        var bookmarks: [Track.ID: Int64] = [:]
        var plays: [Play] = []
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
    private final class Store: Sendable {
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
            try record(request.body, in: state)
            try await reply.send(204)
        case ("GET", "listening"):
            let range = (Int64(request.query["from"] ?? "") ?? 0)..<(Int64(request.query["to"] ?? "") ?? .max)
            let plays = state.now.withLock { $0.plays.filter { range.contains($0.playedAt) } }
            try await reply.send(json: #"{"items":\#(json(plays)),"total":\#(plays.count)}"#)
        case ("GET", "bookmarks"):
            let ids = (request.query["trackIds"] ?? "").split(separator: ",").map { Track.ID(String($0)) }
            let bookmarks = state.now.withLock { $0.bookmarks }
            let found = ids.compactMap { id in bookmarks[id].map { bookmark(of: id, at: $0) } }
            try await reply.send(json: "[\(found.joined(separator: ","))]")
        case ("PUT", "bookmarks"):
            let position = try JSONDecoder().decode([String: Int64].self, from: request.body)["positionMs"] ?? 0
            state.now.withLock { $0.bookmarks[Track.ID(path[1])] = position }
            try await reply.send(json: bookmark(of: Track.ID(path[1]), at: position))
        case ("DELETE", "bookmarks"):
            state.now.withLock { $0.bookmarks[Track.ID(path[1])] = nil }
            try await reply.send(204)
        case ("GET", "stream"): try await reply.send(file: silence(seconds: 2), type: "audio/wav", for: request)
        case ("GET", "events"): try await streamEvents(to: reply, state)
        default: try await reply.send(404, json: #"{"error":{"code":"not_found","message":""}}"#)
        }
    }

    private static func queue(_ queue: Queue) throws -> String {
        let known = queue.trackIds.compactMap { id in tracks.first { $0.id == id } }
        var answer = try JSONSerialization.jsonObject(with: JSONEncoder().encode(queue)) as? [String: Any] ?? [:]
        answer["changedBy"] = "web"
        answer["tracks"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(known))
        return String(decoding: try JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
    }

    private static func bookmark(of track: Track.ID, at position: Int64) -> String {
        #"{"trackId":"\#(track.rawValue)","positionMs":\#(position)}"#
    }

    private static func record(_ body: Data, in state: Store) throws {
        struct Scrobble: Decodable {
            var trackId: Track.ID
            var submission: Bool
            var time: Int64?
            var player: String
        }
        let scrobble = try JSONDecoder().decode(Scrobble.self, from: body)
        guard scrobble.submission else { return }
        let play = Play(trackId: scrobble.trackId, playedAt: scrobble.time ?? 0, client: scrobble.player)
        state.now.withLock { $0.plays.append(play) }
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

    private static func json(_ value: some Encodable) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }
}

/// A WAV file: 8,000 samples a second, 16 bits, one channel.
private func silence(seconds: Int) -> Data {
    let size = seconds * 16_000
    func bytes(_ numbers: UInt32...) -> Data {
        numbers.reduce(into: Data()) { $0 += withUnsafeBytes(of: $1.littleEndian, Array.init) }
    }
    return Data("RIFF".utf8) + bytes(UInt32(36 + size)) + Data("WAVEfmt ".utf8)
        + bytes(16, 1 | 1 << 16, 8000, 16_000, 2 | 16 << 16)
        + Data("data".utf8) + bytes(UInt32(size)) + Data(count: size)
}
