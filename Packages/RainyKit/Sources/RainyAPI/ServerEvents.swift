import Foundation
import RainyModel

public enum ServerEvent: Equatable, Sendable {
    /// The connection was down before this moment and events may be lost: anything may have changed.
    case reconnected
    /// The library changed. For a reason the app does not know, anything in it may have.
    case library(LibraryReason)
    /// Everybody who listens now.
    case nowPlaying([NowPlayingEntry])
    /// The session is over. This is the last event.
    case signedOut
}

public struct LibraryReason: OpenCode {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let scan = LibraryReason(rawValue: "scan")
    /// A scan that found nothing new. Only files that are read on request, such as lyrics, may differ.
    public static let scanUnchanged = LibraryReason(rawValue: "scan_unchanged")
    public static let rescan = LibraryReason(rawValue: "rescan")
    public static let tags = LibraryReason(rawValue: "tags")
    public static let tagRebuild = LibraryReason(rawValue: "tag_rebuild")
    public static let encoding = LibraryReason(rawValue: "encoding")
    public static let lyrics = LibraryReason(rawValue: "lyrics")
    public static let segments = LibraryReason(rawValue: "segments")
    public static let cover = LibraryReason(rawValue: "cover")
    public static let rename = LibraryReason(rawValue: "rename")
    public static let delete = LibraryReason(rawValue: "delete")
    public static let restore = LibraryReason(rawValue: "restore")
    public static let purge = LibraryReason(rawValue: "purge")
    public static let upload = LibraryReason(rawValue: "upload")
    public static let download = LibraryReason(rawValue: "download")
    public static let relink = LibraryReason(rawValue: "relink")
    public static let libraries = LibraryReason(rawValue: "libraries")
    public static let programs = LibraryReason(rawValue: "programs")
    /// Members of groups, or merged names.
    public static let artists = LibraryReason(rawValue: "artists")
}

extension APIClient {
    /// What happens on the server, for as long as somebody listens. A lost connection is made again; the stream ends
    /// only after `signedOut`.
    ///
    /// After the app was suspended, a new stream connects at once. It cannot know what happened before it started.
    public func events() -> AsyncStream<ServerEvent> {
        events(timing: EventTiming())
    }

    func events(timing: EventTiming) -> AsyncStream<ServerEvent> {
        AsyncStream { continuation in
            let connection = Task {
                await follow(timing: timing) { continuation.yield($0) }
                continuation.finish()
            }
            continuation.onTermination = { _ in connection.cancel() }
        }
    }

    private func follow(timing: EventTiming, report: (ServerEvent) -> Void) async {
        var failures = 0
        var mayHaveMissed = false
        while !Task.isCancelled {
            do {
                let bytes = try await openEvents(silence: timing.silence)
                failures = 0
                if mayHaveMissed { report(.reconnected) }
                var parser = EventParser()
                for try await byte in bytes {
                    if let message = parser.read(byte), let event = ServerEvent(message) { report(event) }
                }
            } catch let error as APIError where error.isSignedOut {
                return report(.signedOut)
            } catch {
                // Whatever went wrong, the answer is to connect again.
            }
            mayHaveMissed = true
            try? await Task.sleep(for: timing.pause(failures))
            failures += 1
        }
    }

    private func openEvents(silence: TimeInterval) async throws -> URLSession.AsyncBytes {
        var request = URLRequest(url: credential.address.url(["events"]), timeoutInterval: silence)
        request.authorize(with: credential.token)
        let (bytes, response) = try await HTTP.eventSession.bytes(for: request, delegate: Redirects.refused)
        guard let response = response as? HTTPURLResponse else { throw APIError.invalidAnswer }
        guard response.statusCode == 200 else {
            var body = Data()
            // Far more than Rainy's reason. What something else sends might never end.
            for try await byte in bytes.prefix(4096) { body.append(byte) }
            throw APIError(response, body: body)
        }
        guard response.mimeType == "text/event-stream" else { throw APIError.invalidAnswer }
        return bytes
    }
}

struct EventTiming: Sendable {
    /// Seconds without data after which a connection counts as dead. The server sends something every 25.
    var silence: TimeInterval = 60
    /// How long to wait after a number of failures in a row: 1 to 30 seconds, each up to half shorter at random, so
    /// that a restarted server is not asked by everybody at once.
    var pause: @Sendable (_ failures: Int) -> Duration = { failures in
        .seconds(min(30, pow(2, Double(failures))) * .random(in: 0.5...1))
    }
}

extension ServerEvent {
    init?(_ message: EventParser.Message) {
        struct Change: Decodable { let reason: LibraryReason }

        let data = Data(message.data.utf8)
        switch message.name {
        case "library":
            let change = try? JSONDecoder().decode(Change.self, from: data)
            self = .library(change?.reason ?? LibraryReason(rawValue: ""))
        case "nowPlaying":
            guard let entries = try? JSONDecoder().decode([NowPlayingEntry].self, from: data) else { return nil }
            self = .nowPlaying(entries)
        default:
            return nil
        }
    }
}
