import Foundation
import LoopbackServer
import RainyAPI
import RainyModel
import Testing
@testable import RainyScreens

@MainActor
final class SignInModelTests {
    /// Keeps what the sign-in ended with.
    @MainActor
    private final class Result {
        var credential: Credential?
        var error: CredentialStoreError?
        /// The listener keeps the account that is here.
        var isDeclined = false

        func finish(_ credential: Credential) throws(CredentialStoreError) -> Bool {
            if let error { throw error }
            if !isDeclined { self.credential = credential }
            return !isDeclined
        }
    }

    private let result = Result()
    /// A server stops when nobody holds on to it.
    private var servers: [LoopbackServer] = []

    /// A server whose account needs the password `right` and the code `123456`.
    /// - Parameter gate: It answers a sign-in only when this has ended.
    private func server(
        version: String = "v0.5.0", demo: Bool = false, gate: AsyncStream<Never>? = nil
    ) async throws -> LoopbackServer {
        let server = try await LoopbackServer { request, reply in
            if request.path == "/api/auth/status" {
                let user = demo ? #"{"id": "d1", "username": "demo"}"# : "null"
                return try await reply.send(json: """
                {"initialized": true, "version": "\(version)", "demo": \(demo), "user": \(user)}
                """)
            }
            if let gate { for await _ in gate {} }
            let login = try JSONDecoder().decode([String: String?].self, from: request.body)
            let refusal: String? = if login["password"] != "right" {
                "unauthorized"
            } else if login["code"] == nil {
                "totp_required"
            } else {
                login["code"] == "123456" ? nil : "totp_invalid"
            }
            if let refusal {
                return try await reply.send(401, json: #"{"error": {"code": "\#(refusal)", "message": ""}}"#)
            }
            try await reply.send(
                headers: ["Set-Cookie": "rainy_session=synthetic; Path=/; HttpOnly"],
                json: #"{"id": "u1", "username": "listener"}"#
            )
        }
        servers.append(server)
        return server
    }

    private func model(at server: LoopbackServer? = nil) -> SignInModel {
        let model = SignInModel(finish: result.finish)
        model.address = server?.url.absoluteString ?? ""
        return model
    }

    @Test func passwordAndCode() async throws {
        let model = try await model(at: server())
        #expect(model.canSubmit)
        await model.submit()
        #expect(model.step == .password)
        #expect(!model.canSubmit)

        (model.username, model.password) = (" listener ", "wrong")
        await model.submit()
        #expect(model.problem == .refused(.wrongCredentials))
        model.password = "right"
        await model.submit()
        #expect(model.step == .code)
        #expect(model.problem == nil)

        model.code = "000 000"
        await model.submit()
        #expect(model.problem == .refused(.wrongCode))
        #expect(model.code.isEmpty)
        model.code = "123 456"
        await model.submit()
        #expect(model.problem == nil)
        #expect(result.credential?.username == "listener")
        #expect(model.password.isEmpty)
    }

    @Test func aDemoServerIsEnteredAtOnce() async throws {
        let model = try await model(at: server(demo: true))
        await model.submit()
        #expect(result.credential?.userId == "d1")
        #expect(result.credential?.token == nil)
    }

    @Test func addressesThatCannotWork() async throws {
        let model = model()
        #expect(!model.canSubmit)
        model.address = "https://music.example/rainy"
        await model.submit()
        #expect(model.problem == .address(.hasPath))
        model.address = try await server(version: "v0.3.0").url.absoluteString
        await model.submit()
        #expect(model.problem == .refused(.outdated(version: "v0.3.0")))
        #expect(model.step == .address)
    }

    @Test func goingBackForgetsThePassword() async throws {
        let model = try await model(at: server())
        await model.submit()
        (model.username, model.password) = ("listener", "right")
        await model.submit()
        model.goBack()
        #expect(model.step == .password)
        model.goBack()
        #expect(model.step == .address)
        #expect(model.password.isEmpty)
        #expect(model.server == nil)
    }

    @Test func thereIsNoWayBackWhileTheServerAnswers() async throws {
        let (gate, answer) = AsyncStream<Never>.makeStream()
        defer { answer.finish() }
        let model = try await model(at: server(gate: gate))
        await model.submit()
        (model.username, model.password) = ("listener", "right")
        let signingIn = Task { await model.submit() }
        try await until { model.isWorking }
        model.goBack()
        answer.finish()
        await signingIn.value
        #expect(model.step == .code)
        #expect(model.server != nil)
        model.goBack()
        #expect(model.step == .password)
    }

    @Test func signingInAgainKeepsTheAccount() async throws {
        let server = try await server()
        let old = Credential(
            id: UUID(), address: try ServerAddress(server.url.absoluteString), userId: "u1", username: "listener",
            token: SessionToken("old")
        )
        let model = SignInModel(again: old, finish: result.finish)
        #expect(model.step == .password)
        #expect(model.username == "listener")
        model.password = "right"
        await model.submit()
        model.goBack()
        #expect(model.step == .password)
        await model.submit()
        model.code = "123456"
        await model.submit()
        #expect(result.credential?.id == old.id)
        #expect(result.credential?.token != old.token)
    }

    /// The code went with the password, so both are asked for once more.
    @Test func anAccountThatTheListenerDeclinesLeadsBackToThePassword() async throws {
        let server = try await server()
        let old = Credential(
            id: UUID(), address: try ServerAddress(server.url.absoluteString), userId: "u0", username: "listener",
            token: SessionToken("old")
        )
        result.isDeclined = true
        let model = SignInModel(again: old, finish: result.finish)
        model.password = "right"
        await model.submit()
        model.code = "123456"
        await model.submit()
        #expect(result.credential == nil)
        #expect(model.step == .password)
        #expect(model.problem == nil)
        #expect((model.username, model.password, model.code) == ("listener", "", ""))
    }

    @Test func anAccountThatCannotBeKept() async throws {
        result.error = .locked
        let model = try await model(at: server(demo: true))
        await model.submit()
        #expect(model.problem == .notKept(.locked))
        #expect(!model.isWorking)
    }
}
