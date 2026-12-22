import Foundation
import LoopbackServer
@testable import RainyAPI
import RainyModel
import Synchronization
import Testing

struct EventParserTests {
    @Test(arguments: ["\n", "\r\n", "\r"])
    func messages(lineEnd: String) {
        let stream = [
            "retry: 5000", ": connected", "",
            "event: library", #"data: {"reason":"tags"}"#, "",
            ": ping", "",
            "data:one", "data: two", "", "",
            "event: cut off",
        ].joined(separator: lineEnd)
        #expect(messages(in: stream) == [
            EventParser.Message(name: "library", data: #"{"reason":"tags"}"#),
            EventParser.Message(name: "", data: "one\ntwo"),
        ])
    }

    @Test func textThatIsNotASCII() {
        #expect(messages(in: "data: 雨\n\n") == [EventParser.Message(name: "", data: "雨")])
    }

    private func messages(in stream: String) -> [EventParser.Message] {
        var parser = EventParser()
        return stream.utf8.compactMap { parser.read($0) }
    }
}

@Suite(.timeLimit(.minutes(1)))
struct ServerEventTests {
    @Test func whatTheEventsMean() {
        #expect(event("library", #"{"reason":"scan_unchanged"}"#) == .library(.scanUnchanged))
        #expect(event("library", #"{"reason":"new_moon"}"#) == .library(LibraryReason(rawValue: "new_moon")))
        #expect(event("library", "?") == .library(LibraryReason(rawValue: "")))
        #expect(event("scan", #"{"scanning":true}"#) == nil)

        let listeners = #"[{"userId":"u1","username":"a","trackId":"t1","player":"web","since":1766300000000}]"#
        guard case .nowPlaying(let entries) = event("nowPlaying", listeners) else {
            Issue.record("not a nowPlaying event")
            return
        }
        #expect(entries.map(\.trackId) == ["t1"])
        #expect(entries.map(\.since) == [Date(millisecondsSince1970: 1_766_300_000_000)])
    }

    @Test func aLostConnectionIsMadeAgain() async throws {
        let server = try await eventServer { connection, reply in
            try await reply.write(library(connection == 1 ? "tags" : "scan"))
            if connection == 2 { try await Task.sleep(for: .seconds(30)) }
        }
        #expect(try await events(3, of: server) == [.library(.tags), .reconnected, .library(.scan)])
        #expect(server.requests.map(\.path) == ["/api/events", "/api/events"])
        #expect(server.requests.first?.headers["authorization"] == "Bearer test-token")
    }

    @Test func aFirstConnectionThatTookSeveralTriesMayHaveMissedEvents() async throws {
        let tries = Mutex(0)
        let server = try await LoopbackServer { _, reply in
            switch tries.withLock({ $0 += 1; return $0 }) {
            case 1: try await reply.send(503)
            case 2: try await reply.send(headers: ["Content-Type": "text/html"], body: portalPage)
            // A proxy's own, which says nothing about the session.
            case 3: try await reply.send(401, headers: ["Content-Type": "text/html"], body: portalPage)
            default: try await stream(reply) { try await Task.sleep(for: .seconds(30)) }
            }
        }
        #expect(try await events(1, of: server) == [.reconnected])
        #expect(server.requests.count == 4)
    }

    @Test func aSilentConnectionIsDead() async throws {
        let server = try await eventServer { _, _ in try await Task.sleep(for: .seconds(30)) }
        #expect(try await events(2, of: server, silence: 0.2) == [.reconnected, .reconnected])
    }

    @Test func theEndOfTheSessionEndsTheStream() async throws {
        let server = try await LoopbackServer { _, reply in try await reply.send(401, json: unauthorized) }
        #expect(try await events(.max, of: server) == [.signedOut])
        #expect(server.requests.count == 1)
    }

    @Test func theWaitStartsOverOnceConnected() async throws {
        let tries = Mutex(0)
        let server = try await LoopbackServer { _, reply in
            switch tries.withLock({ $0 += 1; return $0 }) {
            case 1, 2, 4: try await reply.send(502)
            case 3: try await stream(reply) {}
            default: try await reply.send(401, json: unauthorized)
            }
        }
        let waits = Mutex<[Int]>([])
        let timing = EventTiming { failures in
            waits.withLock { $0.append(failures) }
            return .zero
        }
        for await _ in try client(of: server).events(timing: timing) {}
        #expect(waits.withLock { $0 } == [0, 1, 0, 1])
    }

    @Test(arguments: [(0, 0.5...1.0), (1, 1.0...2.0), (4, 8.0...16.0), (5, 15.0...30.0), (5000, 15.0...30.0)])
    func waitsGrowToHalfAMinute(failures: Int, seconds: ClosedRange<Double>) {
        for _ in 1...20 { #expect(seconds.contains(EventTiming().pause(failures) / .seconds(1))) }
    }

    @Test func theConnectionClosesWhenNobodyListens() async throws {
        let (closings, closed) = AsyncStream<Void>.makeStream()
        let server = try await eventServer { _, reply in
            defer { closed.yield() }
            try await reply.write(library("tags"))
            while true {
                try await reply.write(Data(": ping\n\n".utf8))
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        #expect(try await events(1, of: server) == [.library(.tags)])
        _ = await closings.first { true }
        #expect(server.requests.count == 1)
    }

    private let unauthorized = #"{"error": {"code": "unauthorized", "message": "no session"}}"#

    private func event(_ name: String, _ data: String) -> ServerEvent? {
        ServerEvent(EventParser.Message(name: name, data: data))
    }

    private func library(_ reason: String) -> Data {
        Data("event: library\ndata: {\"reason\":\"\(reason)\"}\n\n".utf8)
    }

    /// The first events, without a pause between two connections.
    private func events(
        _ count: Int,
        of server: LoopbackServer,
        silence: TimeInterval = 30
    ) async throws -> [ServerEvent] {
        var events: [ServerEvent] = []
        for await event in try client(of: server).events(timing: EventTiming(silence: silence) { _ in .zero }) {
            events.append(event)
            if events.count == count { break }
        }
        return events
    }

    /// Opens an event stream for every connection, and closes it when `handler`, which gets the connection's number,
    /// returns.
    private func eventServer(
        handler: @escaping @Sendable (Int, LoopbackServer.Reply) async throws -> Void
    ) async throws -> LoopbackServer {
        let connections = Mutex(0)
        return try await LoopbackServer { _, reply in
            let connection = connections.withLock { $0 += 1; return $0 }
            try await stream(reply) { try await handler(connection, reply) }
        }
    }
}

private func stream(_ reply: LoopbackServer.Reply, _ body: () async throws -> Void) async throws {
    try await reply.begin(headers: ["Content-Type": "text/event-stream; charset=utf-8"])
    try await reply.write(Data("retry: 5000\n: connected\n\n".utf8))
    try await body()
}
