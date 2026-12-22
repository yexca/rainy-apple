import Foundation
import LoopbackServer
import RainyModel
import RainyPlayer
@testable import RainyAudio

/// Serves one generated song the way Rainy does: the original at `/raw`, transcodes at `/live`.
struct Music {
    var sound = Sound.wav
    var seconds = 6
    /// Bytes a second; nil for as fast as it goes.
    var pace: Int?

    func serve(_ request: LoopbackServer.Request, _ reply: LoopbackServer.Reply) async throws {
        if request.path.hasPrefix("/live") {
            let offset = Double(request.query["offset"] ?? "") ?? 0
            try await reply.begin(headers: ["Content-Type": Sound.adts.type])
            let stream = try await Sound.adts.data(seconds: seconds)
            try await reply.write(stream.droppingADTS(seconds: offset), pace: pace)
            return
        }
        let file = try await sound.data(seconds: seconds)
        guard let pace, let range = request.byteRange(of: file.count) else {
            return try await reply.send(file: file, type: sound.type, for: request)
        }
        try await reply.begin(206, headers: [
            "Content-Type": sound.type,
            "Accept-Ranges": "bytes",
            "Content-Range": "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(file.count)",
        ], length: range.count)
        try await reply.write(file.subdata(in: range), pace: pace)
    }

    /// A server with this song under every id.
    func server() async throws -> LoopbackServer { try await LoopbackServer(handler: serve) }
}

extension LoopbackServer.Reply {
    func write(_ data: Data, pace: Int?) async throws {
        guard let pace else { return try await write(data) }
        var rest = data[...]
        while !rest.isEmpty {
            try await write(Data(rest.prefix(pace / 10)))
            rest = rest.dropFirst(pace / 10)
            try await Task.sleep(for: .milliseconds(100))
        }
    }
}

extension LoopbackServer {
    /// Paths and offsets of the streams that were asked for. AVFoundation tries every one with two bytes first.
    var streams: [String] {
        requests.filter { $0.headers["range"] != "bytes=0-1" }.map { request in
            request.path + (request.query["offset"].map { "@\($0)" } ?? "")
        }
    }

    func address(of source: PlaybackSource) -> StreamAddress {
        switch source {
        case .file(let url), .radio(let url):
            return StreamAddress(url: url)
        case .original(let track):
            let cookie = HTTPCookie(properties: [
                .name: "rainy_session", .value: "synthetic", .path: "/", .originURL: url,
            ])
            return StreamAddress(url: url.appending(path: "raw/\(track)"), cookies: cookie.map { [$0] } ?? [])
        case .transcode(let track, _, let start):
            let query = [URLQueryItem(name: "offset", value: String(start))]
            return StreamAddress(url: url.appending(path: "live/\(track)").appending(queryItems: query))
        }
    }
}

/// Lets a test hold an answer back until it is time.
actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func open() {
        isOpen = true
        for continuation in waiting { continuation.resume() }
        waiting = []
    }

    func pass() async {
        if !isOpen { await withCheckedContinuation { waiting.append($0) } }
    }
}
