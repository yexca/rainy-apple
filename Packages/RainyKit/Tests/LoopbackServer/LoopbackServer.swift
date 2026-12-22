import Foundation
import Network
import Synchronization

/// An HTTP/1.1 server on 127.0.0.1 for tests. It answers one request per connection, streams bodies as slowly as a
/// handler likes, and can drop connections to imitate an outage.
public final class LoopbackServer: Sendable {
    public struct Request: Sendable {
        public let method: String
        /// Percent-decoded, without the query.
        public let path: String
        public let query: [String: String]
        /// Names are in lower case.
        public let headers: [String: String]
        public let body: Data
    }

    public typealias Handler = @Sendable (Request, Reply) async throws -> Void

    public let port: UInt16
    public var url: URL { URL(string: "http://127.0.0.1:\(port)")! }

    /// Every request so far, in order.
    public var requests: [Request] { state.withLock { $0.requests } }

    /// While true, open connections are dropped and new ones are refused.
    public var isOffline: Bool {
        get { state.withLock { $0.isOffline } }
        set {
            let dropped = state.withLock { state in
                state.isOffline = newValue
                return newValue ? Array(state.connections.values) : []
            }
            for connection in dropped { connection.forceCancel() }
        }
    }

    private struct State {
        var requests: [Request] = []
        var connections: [ObjectIdentifier: NWConnection] = [:]
        var isOffline = false
    }

    private let state: Mutex<State>
    private let listener: NWListener
    private let handler: Handler

    /// Starts serving on a free port.
    public init(handler: @escaping Handler) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        self.handler = handler
        state = Mutex(State())

        let (started, starting) = AsyncThrowingStream<UInt16, any Error>.makeStream()
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: starting.yield(listener.port?.rawValue ?? 0)
            case .failed(let error): starting.finish(throwing: error)
            default: break
            }
        }
        // `self` is not complete yet, so connections wait until the port is known.
        let (connections, arriving) = AsyncStream<NWConnection>.makeStream()
        listener.newConnectionHandler = { arriving.yield($0) }
        listener.start(queue: .global())
        var first = started.makeAsyncIterator()
        self.port = try await first.next() ?? 0

        Task { [weak self] in
            for await connection in connections { self?.accept(connection) }
        }
    }

    deinit { stop() }

    /// Closes the port and every connection.
    public func stop() {
        listener.cancel()
        isOffline = true
    }

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        let accepted = state.withLock { state in
            guard !state.isOffline else { return false }
            state.connections[id] = connection
            return true
        }
        guard accepted else { return connection.forceCancel() }
        connection.start(queue: .global())
        Task {
            defer { state.withLock { _ = $0.connections.removeValue(forKey: id) } }
            guard let request = try? await Self.read(from: connection) else { return connection.cancel() }
            state.withLock { $0.requests.append(request) }
            let reply = Reply(connection: connection, omitsBody: request.method == "HEAD")
            do {
                try await handler(request, reply)
                try await reply.end()
            } catch {
                reply.cut()
            }
        }
    }

    // MARK: - Reading a request

    private static func read(from connection: NWConnection) async throws -> Request? {
        let blankLine = Data("\r\n\r\n".utf8)
        var received = Data()
        while received.range(of: blankLine) == nil {
            guard let more = try await receive(from: connection) else { return nil }
            received.append(more)
        }
        guard let headEnd = received.range(of: blankLine) else { return nil }
        let lines = String(decoding: received[..<headEnd.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let start = lines[0].split(separator: " ")
        guard start.count == 3, let target = URLComponents(string: String(start[1])) else { return nil }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[line[..<colon].lowercased()] = value
        }
        var body = Data(received[headEnd.upperBound...])
        while body.count < Int(headers["content-length"] ?? "") ?? 0 {
            guard let more = try await receive(from: connection) else { return nil }
            body.append(more)
        }
        let query = (target.queryItems ?? []).map { ($0.name, $0.value ?? "") }
        return Request(
            method: String(start[0]),
            path: target.path,
            query: Dictionary(query, uniquingKeysWith: { _, last in last }),
            headers: headers,
            body: body
        )
    }

    /// The next bytes, or nil when the client closed the connection.
    private static func receive(from connection: NWConnection) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: data) }
            }
        }
    }
}

extension LoopbackServer {
    /// Answers one request.
    public final class Reply: Sendable {
        private enum Progress { case waiting, chunked, counted, ended }

        private let connection: NWConnection
        private let omitsBody: Bool
        private let progress = Mutex(Progress.waiting)

        fileprivate init(connection: NWConnection, omitsBody: Bool) {
            self.connection = connection
            self.omitsBody = omitsBody
        }

        /// Sends the head. Without a `length` the body is chunked, like a live transcode.
        public func begin(_ status: Int = 200, headers: [String: String] = [:], length: Int? = nil) async throws {
            var fields = headers
            if let length { fields["Content-Length"] = String(length) } else { fields["Transfer-Encoding"] = "chunked" }
            fields["Connection"] = "close"
            let head = ["HTTP/1.1 \(status) -"] + fields.map { "\($0.key): \($0.value)" } + ["", ""]
            progress.withLock { $0 = length == nil ? .chunked : .counted }
            try await transmit(Data(head.joined(separator: "\r\n").utf8))
        }

        public func write(_ data: Data) async throws {
            guard !omitsBody, !data.isEmpty else { return }
            if progress.withLock({ $0 == .chunked }) {
                try await transmit(Data("\(String(data.count, radix: 16))\r\n".utf8) + data + Data("\r\n".utf8))
            } else {
                try await transmit(data)
            }
        }

        /// Sends a whole answer.
        public func send(_ status: Int = 200, headers: [String: String] = [:], body: Data = Data()) async throws {
            try await begin(status, headers: headers, length: body.count)
            try await write(body)
        }

        public func send(_ status: Int = 200, headers: [String: String] = [:], json: String) async throws {
            let headers = headers.merging(["Content-Type": "application/json"]) { given, _ in given }
            try await send(status, headers: headers, body: Data(json.utf8))
        }

        /// Sends a file the way the server sends originals: whole, or the part a `Range` header asks for.
        public func send(file: Data, type: String, for request: Request) async throws {
            var headers = ["Content-Type": type, "Accept-Ranges": "bytes"]
            guard let range = request.byteRange(of: file.count) else {
                return try await send(headers: headers, body: file)
            }
            headers["Content-Range"] = "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(file.count)"
            try await send(206, headers: headers, body: file.subdata(in: range))
        }

        /// Resets the connection in the middle of the answer. A media player takes that for a stall, and an answer that
        /// just ends early for the end of the song.
        public func cut() {
            progress.withLock { $0 = .ended }
            connection.forceCancel()
        }

        fileprivate func end() async throws {
            let last = progress.withLock { progress in
                defer { progress = .ended }
                return progress
            }
            switch last {
            case .waiting:
                try await send(404, body: Data())
                try await end()
            case .chunked:
                if !omitsBody { try await transmit(Data("0\r\n\r\n".utf8)) }
                connection.send(content: nil, contentContext: .finalMessage, completion: .contentProcessed { _ in })
            case .counted:
                connection.send(content: nil, contentContext: .finalMessage, completion: .contentProcessed { _ in })
            case .ended:
                break
            }
        }

        private func transmit(_ data: Data) async throws {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                connection.send(content: data, completion: .contentProcessed { error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                })
            }
        }
    }
}

extension LoopbackServer.Request {
    /// The bytes a `Range: bytes=a-b` header asks for; nil without one.
    public func byteRange(of count: Int) -> Range<Int>? {
        guard let value = headers["range"], value.hasPrefix("bytes="), count > 0 else { return nil }
        let bounds = value.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard bounds.count == 2 else { return nil }
        switch (bounds[0], bounds[1]) {
        case let (first?, last?) where first <= last && first < count: return first..<min(last + 1, count)
        case let (first?, nil) where first < count: return first..<count
        case let (nil, suffix?): return max(0, count - suffix)..<count
        default: return nil
        }
    }
}
