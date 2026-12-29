import Foundation
import LoopbackServer
import RainyModel
import Synchronization
import Testing
@testable import RainyAPI

/// Getting an original, all at once and in pieces.
final class DownloadingTests {
    private let file = URL.temporaryDirectory.appending(path: "RainyTests-\(UUID().uuidString).part")
    private let song = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 / 251) })
    private let version = FileVersion(etag: "\"200000-1\"", byteCount: 200_000)

    deinit { try? FileManager.default.removeItem(at: file) }

    private var content: Data? { try? Data(contentsOf: file) }

    /// Answers as Rainy does, unless a test has something else to say.
    private func server(
        etag: String? = "\"200000-1\"", cutAfter cuts: [Int] = [], file: Data? = nil
    ) async throws -> LoopbackServer {
        let song = file ?? song
        let cuts = Mutex(cuts)
        let part = self.file
        return try await LoopbackServer { request, reply in
            var headers = ["Content-Type": "audio/flac", "Content-Disposition": "attachment; filename=\"a.flac\""]
            headers["ETag"] = etag
            var (status, body) = (200, song)
            if request.headers["range"] != nil, etag != nil, request.headers["if-range"] == etag {
                guard let range = request.byteRange(of: song.count) else {
                    return try await reply.send(416, headers: ["Content-Range": "bytes */\(song.count)"])
                }
                headers["Content-Range"] = "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(song.count)"
                (status, body) = (206, song.subdata(in: range))
            }
            try await reply.begin(status, headers: headers, length: body.count)
            let cut = cuts.withLock { $0.isEmpty ? nil : $0.removeFirst() }
            guard let cut else { return try await reply.write(body) }
            try await reply.write(body.prefix(cut))
            // What the client has not taken yet is lost when the connection breaks.
            while (try? Data(contentsOf: part))?.count != song.count - body.count + cut {
                try await Task.sleep(for: .milliseconds(10))
            }
            reply.cut()
        }
    }

    private func download(
        from server: LoopbackServer, _ version: FileVersion? = nil, size: Int64 = 200_000,
        onStart: @escaping @Sendable (FileVersion) async -> Bool = { _ in true }
    ) async throws -> Int64 {
        try await client(of: server).download(
            "t/1", to: PartialFile(url: file, version: version), size: size, usesCellular: false, onStart: onStart
        )
    }

    private func error(
        from server: LoopbackServer, _ version: FileVersion? = nil, size: Int64 = 200_000
    ) async -> DownloadError? {
        do {
            _ = try await download(from: server, version, size: size)
            return nil
        } catch {
            return error as? DownloadError
        }
    }

    // MARK: From the start

    @Test func theFileIsTheOriginal() async throws {
        let server = try await server()
        let versions = Mutex<[FileVersion]>([])
        let size = try await download(from: server) { version in
            versions.withLock { $0.append(version) }
            return true
        }
        #expect(size == 200_000)
        #expect(content == song)
        #expect(versions.withLock { $0 } == [version])
        let request = try #require(server.requests.first)
        #expect(request.path == "/api/download/t/1")
        #expect(request.headers["authorization"] == "Bearer test-token")
        #expect(request.headers["range"] == nil)
        #expect(request.headers["accept-encoding"] == "identity")
    }

    @Test func theNetworkIsTheListenersChoice() throws {
        let client = APIClient(try credential(at: URL(string: "https://music.example.com")!))
        for isAllowed in [true, false] {
            let request = client.downloadRequest(for: "t1", from: 0, of: nil, usesCellular: isAllowed)
            #expect(request.allowsExpensiveNetworkAccess == isAllowed)
            #expect(request.allowsConstrainedNetworkAccess == isAllowed)
        }
    }

    @Test func nothingIsWrittenWhenNobodyWantsIt() async throws {
        let server = try await server()
        await #expect(throws: DownloadError.request(.canceled)) {
            try await self.download(from: server) { _ in false }
        }
        #expect(content == Data())
    }

    // MARK: Going on

    @Test func itGoesOnWhereItBrokeOff() async throws {
        let server = try await server(cutAfter: [70_000, 50_000])
        for length in [70_000, 120_000] {
            #expect(await error(from: server, length == 70_000 ? nil : version) == .request(.lost))
            #expect(content == song.prefix(length))
        }
        #expect(try await download(from: server, version) == 200_000)
        #expect(content == song)
        #expect(server.requests.map { $0.headers["range"] ?? "" } == ["", "bytes=70000-", "bytes=120000-"])
        #expect(server.requests.map { $0.headers["if-range"] ?? "" } == ["", "\"200000-1\"", "\"200000-1\""])
    }

    @Test func whatIsAllThereIsNotAskedForAgain() async throws {
        let server = try await server()
        try song.write(to: file)
        #expect(try await download(from: server, version) == 200_000)
        #expect(server.requests.isEmpty)
    }

    /// Two versions never end up in one file, and nobody takes the old piece for the new version's.
    @Test func anotherVersionStartsOver() async throws {
        let server = try await server()
        try Data(repeating: 7, count: 90_000).write(to: file)
        let old = FileVersion(etag: "\"190000-1\"", byteCount: 190_000)
        let before = Mutex<Data?>(nil)
        let size = try await download(from: server, old) { [file] version in
            before.withLock { $0 = try? Data(contentsOf: file) }
            return version.etag == "\"200000-1\""
        }
        #expect(size == 200_000)
        #expect(before.withLock { $0 } == Data())
        #expect(content == song)
    }

    @Test(arguments: [nil, "W/\"weak\""])
    func withoutAStrongETagEveryTryStartsOver(etag: String?) async throws {
        let server = try await server(etag: etag, cutAfter: [70_000])
        #expect(await error(from: server) == .request(.lost))
        #expect(try await download(from: server, FileVersion(etag: nil, byteCount: 200_000)) == 200_000)
        #expect(content == song)
        #expect(server.requests.allSatisfy { $0.headers["range"] == nil })
    }

    /// A piece that is longer than the file belongs to no version of it.
    @Test func aRangeTheServerDoesNotHaveStartsOverOnce() async throws {
        let server = try await server()
        try Data(count: 300_000).write(to: file)
        #expect(try await download(from: server, FileVersion(etag: version.etag, byteCount: 400_000)) == 200_000)
        #expect(content == song)
        #expect(server.requests.count == 2)

        let stubborn = try await LoopbackServer { _, reply in try await reply.send(416) }
        try Data(count: 10).write(to: file)
        #expect(await error(from: stubborn, version) != nil)
        #expect(stubborn.requests.count == 2)
    }

    @Test(arguments: ["bytes 0-199999/200000", "bytes 60000-199999/200000", "nonsense", nil])
    func aPieceFromSomewhereElseIsNotAdded(range: String?) async throws {
        let song = song
        let server = try await LoopbackServer { request, reply in
            var headers = ["Content-Disposition": "attachment", "ETag": "\"200000-1\""]
            guard request.headers["range"] != nil else { return try await reply.send(headers: headers, body: song) }
            headers["Content-Range"] = range
            try await reply.send(206, headers: headers, body: song)
        }
        try song.prefix(70_000).write(to: file)
        #expect(try await download(from: server, version) == 200_000)
        #expect(content == song)
    }

    // MARK: Is it complete?

    /// A proxy that closes the connection makes it look like the end.
    @Test func anAnswerWithoutALengthNeedsTheRightSize() async throws {
        let song = song
        let server = try await LoopbackServer { _, reply in
            try await reply.begin(headers: ["Content-Disposition": "attachment"])
            try await reply.write(song)
        }
        #expect(try await download(from: server) == 200_000)
        for size in [0, 199_999, 200_001] as [Int64] {
            #expect(await error(from: server, size: size) == .request(.invalidAnswer))
        }
    }

    // MARK: Other answers

    @Test(arguments: [401, 403, 404, 500, 503])
    func whatTheServerRefusesIsNotMusic(status: Int) async throws {
        let server = try await LoopbackServer { _, reply in
            try await reply.send(status, json: #"{"error":{"code":"internal","message":""}}"#)
        }
        try song.prefix(70_000).write(to: file)
        guard case .request(.server(status, .internal, _)) = await error(from: server, version) else {
            Issue.record("Not the server's answer")
            return
        }
        #expect(content == song.prefix(70_000), "The next try goes on from there")
    }

    @Test func aRedirectIsNotFollowed() async throws {
        let elsewhere = try await server()
        let server = try await LoopbackServer { _, reply in
            try await reply.send(302, headers: ["Location": elsewhere.url.absoluteString + "/api/download/t1"])
        }
        #expect(await error(from: server) == .request(.invalidAnswer))
        #expect(elsewhere.requests.isEmpty)
        #expect(content == Data())
    }

    /// Whatever a Wi-Fi shows before it lets anybody through.
    @Test func aPageIsNoFile() async throws {
        let server = try await LoopbackServer { _, reply in
            try await reply.send(headers: ["Content-Type": "text/html"], body: portalPage)
        }
        try song.prefix(70_000).write(to: file)
        #expect(await error(from: server, version) == .request(.invalidAnswer))
        #expect(content == song.prefix(70_000))
    }

    @Test func aServerThatIsAwayIsUnreachable() async throws {
        let server = try await server()
        server.stop()
        guard case .request(.unreachable) = await error(from: server) else {
            Issue.record("Not unreachable")
            return
        }
    }

    @Test func aDownloadThatIsStoppedKeepsWhatIsThere() async throws {
        let (never, _) = AsyncStream<Never>.makeStream()
        let song = song
        let server = try await LoopbackServer { _, reply in
            let headers = ["Content-Disposition": "attachment", "ETag": "\"200000-1\""]
            try await reply.begin(headers: headers, length: song.count)
            try await reply.write(song.prefix(70_000))
            for await _ in never {}
        }
        let (progress, note) = AsyncStream<Int64>.makeStream()
        let (client, target) = (try client(of: server), PartialFile(url: file))
        let download = Task {
            try await client.download(
                "t1", to: target, size: 200_000, usesCellular: false, onProgress: { note.yield($0) }
            )
        }
        for await _ in progress { break }
        download.cancel()
        await #expect(throws: DownloadError.request(.canceled)) { try await download.value }
        let left = try #require(content)
        #expect(!left.isEmpty)
        #expect(left == song.prefix(left.count))

        // Also when it never began.
        let late = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await client.download("t1", to: target, size: 200_000, usesCellular: false)
        }
        await #expect(throws: DownloadError.request(.canceled)) { try await late.value }
    }

    // MARK: Errors of the device

    @Test func errorsOfTheDeviceAreNotTheServers() async throws {
        #expect(DownloadError(POSIXError(.ENOSPC)) == .notWritten(isDiskFull: true))
        #expect(DownloadError(POSIXError(.EIO)) == .notWritten(isDiskFull: false))
        #expect(DownloadError(CocoaError(.fileWriteOutOfSpace)) == .notWritten(isDiskFull: true))
        let full = CocoaError(.fileWriteUnknown, userInfo: [NSUnderlyingErrorKey: POSIXError(.ENOSPC)])
        #expect(DownloadError(full) == .notWritten(isDiskFull: true))
        #expect(DownloadError(CocoaError(.fileWriteNoPermission)) == .notWritten(isDiskFull: false))
        let server = try await server()
        let nowhere = PartialFile(url: file.appending(path: "nowhere/song.part"))
        await #expect(throws: DownloadError.notWritten(isDiskFull: false)) {
            try await client(of: server).download("t1", to: nowhere, size: 1, usesCellular: false)
        }
    }

    @Test(arguments: [
        (URLError.NetworkUnavailableReason.expensive, false), (.cellular, false), (.constrained, true),
    ])
    func aNetworkThatIsNotAllowedIsNotAnOutage(reason: URLError.NetworkUnavailableReason, isLowData: Bool) {
        let error = URLError(.notConnectedToInternet, userInfo: [
            NSURLErrorNetworkUnavailableReasonKey: reason.rawValue,
        ])
        #expect(DownloadError(error) == .networkNotAllowed(isLowData: isLowData))
    }
}

private extension APIError {
    static let lost = APIError.unreachable(.networkConnectionLost)
}
