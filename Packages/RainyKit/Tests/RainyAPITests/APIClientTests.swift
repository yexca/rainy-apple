import Foundation
import LoopbackServer
@testable import RainyAPI
import RainyModel
import Testing

@Suite(.timeLimit(.minutes(1)))
struct APIClientTests {
    @Test func requestsCarryTheSessionAndNoCookie() async throws {
        let server = try await LoopbackServer { _, reply in
            try await reply.send(headers: ["Set-Cookie": "rainy_session=other; Path=/"], json: #"{"id": "u1"}"#)
        }
        let client = try client(of: server)
        for _ in 1...2 { _ = try await client.send(.me) }

        #expect(server.requests.map { $0.headers["authorization"] } == ["Bearer test-token", "Bearer test-token"])
        #expect(server.requests.allSatisfy { $0.headers["cookie"] == nil })
    }

    @Test func aWriteIsAnsweredWithNothing() async throws {
        let server = try await LoopbackServer { _, reply in try await reply.send(204) }
        try await client(of: server).send(.star([Track.ID("t1")], true))
        #expect(server.requests.map(\.method) == ["POST"])
        #expect(server.requests.first?.headers["content-type"] == "application/json")
    }

    // MARK: - Failures

    @Test(arguments: [(401, ErrorCode.unauthorized), (403, .demoReadOnly), (404, .notFound)])
    func theServersOwnErrors(status: Int, code: ErrorCode) async throws {
        let server = try await LoopbackServer { _, reply in
            try await reply.send(status, json: #"{"error": {"code": "\#(code.rawValue)", "message": "no"}}"#)
        }
        let error = await failure(of: .me, on: try client(of: server))
        #expect(error == .server(status: status, code: code, retryAfter: nil))
        #expect(error?.isSignedOut == (status == 401))
    }

    @Test func aBusyServerSaysHowLongToWait() async throws {
        let server = try await LoopbackServer { _, reply in
            let json = #"{"error": {"code": "unavailable", "message": "busy"}}"#
            try await reply.send(503, headers: ["Retry-After": "5"], json: json)
        }
        let error = await failure(of: .loudness(of: "t1"), on: try client(of: server))
        #expect(error == .server(status: 503, code: .unavailable, retryAfter: 5))
    }

    @Test(arguments: [
        (429, ErrorCode.rateLimited), (500, .internal), (501, .notImplemented), (502, .unavailable),
        (504, .unavailable), (520, .internal),
    ])
    func aProxysErrorPageGetsTheCodeOfItsStatus(status: Int, code: ErrorCode) async throws {
        let server = try await LoopbackServer { _, reply in
            try await reply.send(status, headers: ["Content-Type": "text/html"], body: portalPage)
        }
        let error = await failure(of: .me, on: try client(of: server))
        #expect(error == .server(status: status, code: code, retryAfter: nil))
    }

    /// Such as a proxy's 404 for a container that is down, or its own 401.
    @Test(arguments: [400, 401, 403, 404, 409, 413])
    func aRefusalWithoutAReasonIsNotRainys(status: Int) async throws {
        let server = try await LoopbackServer { _, reply in
            try await reply.send(status, headers: ["Content-Type": "text/html"], body: portalPage)
        }
        #expect(await failure(of: .me, on: try client(of: server)) == .invalidAnswer)
    }

    @Test func aPortalsPageIsNoAnswer() async throws {
        let server = try await LoopbackServer { _, reply in
            try await reply.send(headers: ["Content-Type": "text/html"], body: portalPage)
        }
        let client = try client(of: server)
        #expect(await failure(of: .me, on: client) == .invalidAnswer)
        // A play that the portal swallowed must not count as sent.
        #expect(await failure(of: .scrobble("t1", startedAt: .now, player: "Test"), on: client) == .invalidAnswer)
    }

    @Test func redirectsAreNotFollowed() async throws {
        let other = try await LoopbackServer { _, reply in try await reply.send(json: #"{"id": "u1"}"#) }
        let server = try await LoopbackServer { _, reply in
            try await reply.send(302, headers: ["Location": "\(other.url)/api/me"])
        }
        #expect(await failure(of: .me, on: try client(of: server)) == .invalidAnswer)
        #expect(other.requests.isEmpty)
    }

    @Test func aServerThatIsGone() async throws {
        let server = try await LoopbackServer { _, reply in try await reply.send() }
        server.stop()
        #expect(await failure(of: .me, on: try client(of: server)) == .unreachable(.cannotConnectToHost))
    }

    @Test func theLimitCountsAlsoWhileTheAnswerTrickles() async throws {
        let server = try await LoopbackServer { _, reply in
            try await reply.begin()
            while true {
                try await reply.write(Data(" ".utf8))
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        let error = await failure(of: .me, on: try client(of: server), within: .milliseconds(200))
        #expect(error == .unreachable(.timedOut))
    }

    @Test(arguments: [nil, Duration.seconds(30)])
    func cancelingTheTaskEndsTheRequest(limit: Duration?) async throws {
        let (arrivals, arrived) = AsyncStream<Void>.makeStream()
        let server = try await LoopbackServer { _, _ in
            arrived.yield()
            try await Task.sleep(for: .seconds(30))
        }
        let client = try client(of: server)
        let request = Task { await failure(of: .me, on: client, within: limit) }
        _ = await arrivals.first { true }
        request.cancel()
        #expect(await request.value == .canceled)
    }

    private func failure<Response>(
        of endpoint: Endpoint<Response>,
        on client: APIClient,
        within limit: Duration? = nil
    ) async -> APIError? {
        do {
            _ = try await client.send(endpoint, within: limit)
            return nil
        } catch {
            return error
        }
    }
}
