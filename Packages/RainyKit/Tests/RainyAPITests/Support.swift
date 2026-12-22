import Foundation
import LoopbackServer
import RainyAPI

func credential(at url: URL, token: String? = "test-token") throws -> Credential {
    Credential(
        id: UUID(),
        address: try ServerAddress(url.absoluteString),
        userId: "u1",
        username: "listener",
        token: token.map(SessionToken.init)
    )
}

func client(of server: LoopbackServer, coverCache: URLCache? = nil) throws -> APIClient {
    APIClient(try credential(at: server.url), coverCache: coverCache)
}

let portalPage = Data("<!DOCTYPE html><title>Welcome to our Wi-Fi</title>".utf8)
