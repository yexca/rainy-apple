import Foundation

/// One request of the native API and how its answer is read. The routes are static members, so a call reads
/// `client.send(.album(id))`.
public struct Endpoint<Response: Sendable>: Sendable {
    enum Method: String { case get = "GET", post = "POST", put = "PUT", delete = "DELETE" }

    private let path: [String]
    private let method: Method
    private let query: KeyValuePairs<String, String?>
    private let body: (any Encodable & Sendable)?
    /// Seconds the server may stay silent.
    private let patience: TimeInterval
    let decode: @Sendable (Data) throws -> Response

    /// Names the request: its path and parameters, without the server's address.
    public var key: String { ServerAddress.route(path, query: query) }

    /// Reads an answer that was kept; nil when this version of the app cannot.
    public func read(_ answer: Data) -> Response? { try? decode(answer) }

    func request(to address: ServerAddress, token: SessionToken?) throws -> URLRequest {
        var request = URLRequest(url: address.url(path, query: query), timeoutInterval: patience)
        request.httpMethod = method.rawValue
        request.authorize(with: token)
        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }
}

extension Endpoint where Response: Decodable {
    init(
        _ path: String...,
        method: Method = .get,
        query: KeyValuePairs<String, String?> = [:],
        body: (any Encodable & Sendable)? = nil,
        patience: TimeInterval = 30
    ) {
        self.path = path
        self.method = method
        self.query = query
        self.body = body
        self.patience = patience
        decode = { try JSONDecoder().decode(Response.self, from: $0) }
    }
}

extension Endpoint where Response == Void {
    init(_ path: String..., method: Method, body: (any Encodable & Sendable)? = nil) {
        self.path = path
        self.method = method
        query = [:]
        self.body = body
        patience = 30
        // The server answers a write with nothing. A page here means that something else took the request.
        decode = { guard $0.isEmpty else { throw APIError.invalidAnswer } }
    }
}

extension URLRequest {
    mutating func authorize(with token: SessionToken?) {
        guard let token else { return }
        setValue("Bearer \(token.value)", forHTTPHeaderField: "Authorization")
    }
}
