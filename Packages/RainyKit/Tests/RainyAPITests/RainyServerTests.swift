import Foundation
import LoopbackServer
@testable import RainyAPI
import RainyModel
import Testing

struct FindServerTests {
    @Test func aServerThatIsReady() async throws {
        let server = try await answering(version: "v0.4.4")
        let found = try await RainyServer.find(at: ServerAddress(server.url.absoluteString))

        #expect(found.address.url == server.url)
        #expect(found.version == "v0.4.4")
        #expect(found.demoCredential() == nil)
        #expect(server.requests.map(\.path) == ["/api/auth/status"])
    }

    @Test func aDemoServerNeedsNoSignIn() async throws {
        let server = try await LoopbackServer { _, reply in
            try await reply.send(json: """
            {"initialized": true, "version": "v0.5.0", "demo": true, "user": {"id": "d1", "username": "demo"}}
            """)
        }
        let found = try await RainyServer.find(at: ServerAddress(server.url.absoluteString))
        let credential = try #require(found.demoCredential())
        #expect(credential.userId == "d1")
        #expect(credential.token == nil)

        _ = try await APIClient(credential).send(.status)
        #expect(server.requests.last?.headers["authorization"] == nil)
    }

    @Test(arguments: ["v0.4.4", "0.4.4", "v0.4.10", "v0.5", "v1.0.0-rc.1", "dev"])
    func supported(version: String) {
        #expect(RainyServer.isSupported(version))
    }

    @Test(arguments: ["v0.4.3", "0.3.9", "v0.4", "main"])
    func outdated(version: String) async throws {
        let server = try await answering(version: version)
        await #expect(throws: SignInError.outdated(version: version)) { try await find(server) }
    }

    @Test func aServerWithoutAnAccount() async throws {
        let server = try await answering(version: "v0.4.4", initialized: false)
        await #expect(throws: SignInError.notSetUp) { try await find(server) }
    }

    @Test func otherServers() async throws {
        let webSite = try await LoopbackServer { _, reply in
            try await reply.send(headers: ["Content-Type": "text/html"], body: portalPage)
        }
        await #expect(throws: SignInError.notRainy) { try await find(webSite) }

        let otherAPI = try await LoopbackServer { _, reply in try await reply.send(json: #"{"status": "ok"}"#) }
        await #expect(throws: SignInError.notRainy) { try await find(otherAPI) }

        let withoutRoute = try await LoopbackServer { _, reply in try await reply.send(404) }
        await #expect(throws: SignInError.notRainy) { try await find(withoutRoute) }
    }

    @Test func aServerThatIsDown() async throws {
        let proxy = try await LoopbackServer { _, reply in try await reply.send(502, body: portalPage) }
        await #expect(throws: SignInError.failed(.server(status: 502, code: .unavailable, retryAfter: nil))) {
            try await find(proxy)
        }
        proxy.stop()
        await #expect(throws: SignInError.failed(.unreachable(.cannotConnectToHost))) { try await find(proxy) }
    }

    @Test func aRedirectOnTheSameHostLeadsToTheFinalAddress() async throws {
        let target = try await answering(version: "v0.4.4")
        let entrance = try await redirecting(to: "\(target.url)/api/auth/status")
        #expect(try await find(entrance).address.url == target.url)
    }

    @Test func aRedirectToAnotherHostIsNotFollowed() async throws {
        let target = try await answering(version: "v0.4.4")
        let entrance = try await redirecting(to: "http://localhost:\(target.port)/api/auth/status")
        await #expect(throws: SignInError.notRainy) { try await find(entrance) }
        #expect(target.requests.isEmpty)
    }

    @Test func aRedirectToAnotherPathIsNoRainyServer() async throws {
        let server = try await LoopbackServer { request, reply in
            if request.path == "/rainy/api/auth/status" {
                try await reply.send(json: #"{"initialized": true, "version": "v0.4.4"}"#)
            } else {
                try await reply.send(302, headers: ["Location": "/rainy/api/auth/status"])
            }
        }
        await #expect(throws: SignInError.notRainy) { try await find(server) }
    }

    @Test(arguments: [
        ("http://a.example", "https://a.example", true),
        ("https://a.example", "https://A.example:8443", true),
        ("https://a.example", "http://a.example", false),
        ("https://a.example", "https://b.example", false),
    ])
    func followedRedirects(from: String, to: String, isFollowed: Bool) {
        #expect(Redirects.onHost.follows(from: URL(string: from), to: URL(string: to)) == isFollowed)
    }

    @discardableResult
    private func find(_ server: LoopbackServer) async throws -> RainyServer {
        try await RainyServer.find(at: ServerAddress(server.url.absoluteString))
    }

    private func answering(version: String, initialized: Bool = true) async throws -> LoopbackServer {
        try await LoopbackServer { _, reply in
            try await reply.send(json: #"{"initialized": \#(initialized), "user": null, "version": "\#(version)"}"#)
        }
    }

    private func redirecting(to location: String) async throws -> LoopbackServer {
        try await LoopbackServer { _, reply in try await reply.send(302, headers: ["Location": location]) }
    }
}

struct SignInTests {
    @Test func theTokenComesFromTheCookie() async throws {
        let server = try await LoopbackServer { _, reply in
            let cookie = "rainy_session=t0k-en_1; Path=/; Expires=Thu, 21 Jan 2027 10:16:13 GMT; HttpOnly; SameSite=Lax"
            try await reply.send(headers: ["Set-Cookie": cookie], json: #"{"id": "u7", "username": "listener"}"#)
        }
        let id = UUID()
        let credential = try await rainy(at: server).signIn(username: "Listener", password: "p&ss", id: id)

        #expect(credential.id == id)
        #expect(credential.address.url == server.url)
        #expect(credential.userId == "u7")
        #expect(credential.username == "listener")
        #expect(credential.token == SessionToken("t0k-en_1"))

        let request = try #require(server.requests.first)
        #expect(request.method == "POST")
        #expect(request.path == "/api/auth/login")
        #expect(try JSONDecoder().decode([String: String].self, from: request.body) == [
            "username": "Listener", "password": "p&ss",
        ])
    }

    @Test func theCodeIsSentWhenThereIsOne() async throws {
        let server = try await LoopbackServer { _, reply in try await reply.send(500) }
        _ = try? await rainy(at: server).signIn(username: "a", password: "b", code: "123456")
        let body = try JSONDecoder().decode([String: String].self, from: #require(server.requests.first).body)
        #expect(body["code"] == "123456")
    }

    @Test(arguments: [
        (401, "unauthorized", SignInError.wrongCredentials),
        (401, "totp_required", .codeRequired),
        (401, "totp_invalid", .wrongCode),
        (429, "rate_limited", .tooManyAttempts(retryAfter: 300)),
        (500, "internal", .failed(.server(status: 500, code: .internal, retryAfter: 300))),
    ])
    func refusals(status: Int, code: String, error: SignInError) async throws {
        let server = try await LoopbackServer { _, reply in
            let json = #"{"error": {"code": "\#(code)", "message": "no"}}"#
            try await reply.send(status, headers: ["Retry-After": "300"], json: json)
        }
        await #expect(throws: error) { try await rainy(at: server).signIn(username: "a", password: "b") }
    }

    @Test func aRefusalWithoutAWaitingTime() async throws {
        let server = try await LoopbackServer { _, reply in try await reply.send(429) }
        await #expect(throws: SignInError.tooManyAttempts(retryAfter: nil)) {
            try await rainy(at: server).signIn(username: "a", password: "b")
        }
    }

    @Test func anAnswerWithoutASessionIsNotASignIn() async throws {
        let server = try await LoopbackServer { _, reply in
            try await reply.send(headers: ["Set-Cookie": "other=1"], json: #"{"id": "u7"}"#)
        }
        await #expect(throws: SignInError.failed(.invalidAnswer)) {
            try await rainy(at: server).signIn(username: "a", password: "b")
        }
    }

    @Test func thePasswordIsNotSentToAnotherAddress() async throws {
        let other = try await LoopbackServer { _, reply in try await reply.send() }
        let server = try await LoopbackServer { _, reply in
            try await reply.send(307, headers: ["Location": "\(other.url)/api/auth/login"])
        }
        await #expect(throws: SignInError.failed(.invalidAnswer)) {
            try await rainy(at: server).signIn(username: "a", password: "b")
        }
        #expect(other.requests.isEmpty)
    }

    private func rainy(at server: LoopbackServer) throws -> RainyServer {
        RainyServer(address: try ServerAddress(server.url.absoluteString), version: "v0.4.4", demoUser: nil)
    }
}
