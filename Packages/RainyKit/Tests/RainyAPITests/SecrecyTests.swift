import Foundation
import LoopbackServer
import RainyModel
import Testing
@testable import RainyAPI

/// A token or an address that shows up in a printed value ends up in a log sooner or later.
struct SecrecyTests {
    @Test func printedValuesDoNotShowTheToken() throws {
        let credential = try credential(at: URL(string: "https://music.example.com")!)
        let client = APIClient(credential)
        for value in [credential.token as Any, credential, client, [client]] {
            #expect(!everyText(of: value).contains("test-token"))
        }
    }

    @Test func urlsDoNotCarryTheToken() throws {
        let client = APIClient(try credential(at: URL(string: "https://music.example.com")!))
        let urls = [
            client.streamURL(for: "t1"), client.streamURL(for: "t1", as: .mp3, bitrate: 320),
            client.coverURL("al-1_x", size: 512),
            client.downloadRequest(for: "t1", from: 0, of: nil, usesCellular: false).url,
        ]
        for url in urls { #expect(try !#require(url).absoluteString.contains("test-token")) }
    }

    @Test func errorsShowNeitherTokenNorAddress() async throws {
        let server = try await LoopbackServer { _, reply in
            let json = #"{"error": {"code": "internal", "message": "test-token at 127.0.0.1"}}"#
            try await reply.send(500, json: json)
        }
        let client = try client(of: server)
        let answered = await #expect(throws: APIError.self) { try await client.send(.me) }
        server.stop()
        let unanswered = await #expect(throws: APIError.self) { try await client.send(.me) }
        for error in [answered, unanswered] {
            let text = try everyText(of: #require(error)) + (error?.localizedDescription ?? "")
            #expect(!text.contains("test-token"))
            #expect(!text.contains("127.0.0.1"))
        }
    }

    private func everyText(of value: Any) -> String {
        var dumped = ""
        dump(value, to: &dumped)
        return [String(describing: value), String(reflecting: value), dumped].joined(separator: "\n")
    }
}
