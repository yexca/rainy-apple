import AVFoundation
import LoopbackServer
import RainyModel
import RainyPlayer
import Testing
@testable import RainyAudio

@Suite(.uncrowded)
@MainActor
struct PlaybackTests {
    @Test(arguments: [Sound.wav, .flac, .alac, .aac])
    func `an original plays from its start to its end`(sound: Sound) async throws {
        let server = try await Music(sound: sound, seconds: 2).server()
        let rig = Rig(server)
        rig.load(.original())

        try await rig.expect(.playing, at: 0)
        try await rig.expect(.ended, at: 2)
        #expect(rig.states.count == 2, "\(rig.states)")
        #expect(server.requests.allSatisfy { $0.headers["cookie"] == "rainy_session=synthetic" })
    }

    @Test(arguments: [nil, 200_000])
    func `an original can start inside the file`(pace: Int?) async throws {
        let rig = Rig(try await Music(seconds: 20, pace: pace).server())
        rig.load(.original(from: 18))
        try await rig.expect(.playing, at: 18)
        try await rig.expect(.ended, at: 20)
    }

    @Test func `a downloaded file plays without the server`() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).flac")
        try await Sound.flac.data(seconds: 2).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let server = try await Music().server()
        let rig = Rig(server)
        rig.load(LoadRequest(ticket: LoadTicket(number: 1), source: .file(url), start: 0.5))
        try await rig.expect(.playing, at: 0.5)
        try await rig.next(.ended)
        #expect(server.requests.isEmpty)
    }

    @Test func `a transcode is asked for from where it starts and reports file times`() async throws {
        let server = try await Music(seconds: 10).server()
        let rig = Rig(server)
        rig.load(.transcode(from: 7, fileDuration: 10))
        try await rig.expect(.playing, at: 7)
        try await rig.expect(.ended, at: 10)
        #expect(Set(server.streams) == ["/live/a@7.0"])
    }

    @Test func `a transcode that ends early was cut off`() async throws {
        let rig = Rig(try await Music(seconds: 2).server())
        rig.load(.transcode(fileDuration: 10))
        let failed = try await rig.expect(.failed, at: 2)
        #expect(failed.signal.failure == .unreachable)
        #expect(rig.states.contains(where: Rig.Kind.ended.matches) == false)
        #expect(rig.player.items().isEmpty)
    }

    @Test func `a transcode may end up to 3 seconds before the length the server knows`() async throws {
        let rig = Rig(try await Music(seconds: 3).server())
        rig.load(.transcode(fileDuration: 5.5))
        try await rig.expect(.ended, at: 3)
    }

    @Test(arguments: [
        (401, EngineFailure.unauthorized), (403, .forbidden), (404, .missing), (503, .busy), (500, .unreachable),
        (502, .unreachable),
    ])
    func `an error answer is told apart, and the load is gone`(status: Int, failure: EngineFailure) async throws {
        let server = try await LoopbackServer { _, reply in
            try await reply.send(status, json: #"{"error": {"code": "synthetic", "message": "Synthetic."}}"#)
        }
        for (ticket, request) in [(1, LoadRequest.original(1, from: 5)), (2, .transcode(2, from: 5))] {
            let rig = Rig(server)
            rig.load(request)
            let failed = try await rig.next(.failed, of: ticket).signal
            #expect(failed == .failed(failure, at: 5))
            #expect(rig.log.count == 1)
            #expect(rig.player.items().isEmpty)
        }
    }

    @Test func `a server that is not there is unreachable`() async throws {
        let server = try await Music().server()
        server.stop()
        let rig = Rig(server)
        rig.load(.original())
        #expect(try await rig.next(.failed).signal == .failed(.unreachable, at: 0))
    }

    @Test func `data that is not sound is undecodable`() async throws {
        let server = try await LoopbackServer { request, reply in
            try await reply.send(file: Data(repeating: 7, count: 50_000), type: "audio/flac", for: request)
        }
        let rig = Rig(server)
        rig.load(.original())
        #expect(try await rig.next(.failed).signal == .failed(.undecodable, at: 0))
    }

    @Test func `another load replaces the one that plays`() async throws {
        let rig = Rig(try await Music(seconds: 3).server())
        rig.load(.original(1))
        try await rig.next(.playing, of: 1)
        rig.load(.original(2, "b"))
        try await rig.next(.ended, of: 2)
        #expect(rig.states.count == 3)
    }

    @Test func `a stopped engine is silent`() async throws {
        let rig = Rig(try await Music(seconds: 2).server())
        rig.load(.original())
        try await rig.next(.playing)
        rig.call { $0.stop() }
        try await Task.sleep(for: .seconds(1))
        #expect(rig.states.count == 1)
        #expect(rig.player.items().isEmpty)
    }

    // MARK: - Pausing

    @Test func `a pause that was asked for is not reported, and playing goes on where it was`() async throws {
        let rig = Rig(try await Music(seconds: 6).server())
        rig.load(.original())
        try await rig.next(.playing)
        try await Task.sleep(for: .milliseconds(500))
        rig.call { $0.pause() }
        let position = rig.player.currentTime().seconds
        try await Task.sleep(for: .milliseconds(600))
        #expect(rig.states.count == 1)
        let before = rig.log.count
        let resumed = ContinuousClock.now
        rig.call { $0.play() }
        let playing = try await rig.next(.playing, after: before)
        // On a busy machine the report comes late, and the sound has moved on by then.
        let passed = (playing.time - resumed) / .seconds(1)
        let moved = try #require(playing.signal.position) - position
        #expect(moved > -0.1 && moved < passed + 0.1, "\(moved) in \(passed) seconds")
    }

    @Test func `quick pausing and playing reports no pause`() async throws {
        let rig = Rig(try await Music(seconds: 8).server())
        rig.load(.original())
        try await rig.next(.playing)
        for round in 0..<20 {
            rig.call { $0.pause() }
            if round.isMultiple(of: 3) { try await Task.sleep(for: .milliseconds(20)) }
            rig.call { $0.play() }
            if round.isMultiple(of: 2) { try await Task.sleep(for: .milliseconds(30)) }
        }
        let before = rig.log.count
        rig.call { $0.pause() }
        rig.call { $0.play() }
        try await rig.next(.playing, after: before)
        try await Task.sleep(for: .seconds(1.5))
        #expect(rig.states.allSatisfy(Rig.Kind.playing.matches), "\(rig.states)")
    }

    @Test func `a pause nobody asked for is reported`() async throws {
        let rig = Rig(try await Music(seconds: 6).server())
        rig.load(.original())
        try await rig.next(.playing)
        rig.player.pause()
        let paused = try await rig.next(.paused)
        #expect(near(paused.signal.position, rig.player.currentTime().seconds, within: 0.05))
        let before = rig.log.count
        rig.call { $0.play() }
        try await rig.next(.playing, after: before)
    }

    @Test func `a load that is paused at once waits for play`() async throws {
        let rig = Rig(try await Music(seconds: 3).server())
        rig.load(.original())
        rig.call { $0.pause() }
        try await Task.sleep(for: .seconds(1))
        #expect(rig.log.isEmpty)
        rig.call { $0.play() }
        try await rig.expect(.playing, at: 0)
    }

    // MARK: - Radio

    @Test func `a station plays live, cannot be sought, and is requested again after a pause`() async throws {
        let server = try await Music(seconds: 30, pace: 40_000).server()
        let rig = Rig(server)
        rig.load(.radio(server.url.appending(path: "live/station")))
        try await rig.next(.playing)
        let requests = server.streams.count
        rig.call { $0.seek(to: 20) }
        try await Task.sleep(for: .milliseconds(500))
        #expect(rig.states.count == 1)
        #expect(server.streams.count == requests)

        rig.call { $0.pause() }
        #expect(rig.player.items().isEmpty)
        let before = rig.log.count
        rig.call { $0.play() }
        try await rig.expect(.playing, after: before, at: 0)
        #expect(server.streams.count > requests)
    }

    @Test func `a station that stops sending has failed`() async throws {
        let server = try await Music(seconds: 2).server()
        let rig = Rig(server)
        rig.load(.radio(server.url.appending(path: "live/station")))
        #expect(try await rig.next(.failed).signal.failure == .unreachable)
    }

    // MARK: - Formats

    @Test(arguments: [
        ("mp3", "mp3"), ("aac", "aac"), ("flac", "flac"), ("wav", "wav/pcm"), ("wav", "wav"), ("aif", "aiff/pcm"),
        ("m4a", "mp4/aac"), ("m4a", "mp4/alac"), ("m4b", "mov/aac"), ("m4a", ""), ("opus", "ogg/opus"),
        ("ogg", "ogg/opus"),
    ])
    func `formats of the system are played as they are`(suffix: String, codec: String) {
        #expect(canPlay(suffix, codec))
    }

    @Test(arguments: [
        ("wv", "wavpack"), ("ape", "ape"), ("tta", "tta"), ("wma", "asf/wma"), ("dsf", "dsf/dsd"),
        ("mpc", "musepack"), ("m4a", "mp4/ac-3"), ("ogg", "ogg/speex"), ("oga", "flac"), ("ogg", ""), ("", ""),
    ])
    func `other formats are not`(suffix: String, codec: String) {
        #expect(canPlay(suffix, codec) == false)
    }

    @Test func `Vorbis plays on the Mac only`() {
        #if os(macOS)
        #expect(canPlay("ogg", "ogg/vorbis"))
        #else
        #expect(canPlay("ogg", "ogg/vorbis") == false)
        #endif
    }

    private func canPlay(_ suffix: String, _ codec: String) -> Bool {
        var track = Track(id: "a")
        track.suffix = suffix
        track.codec = codec
        return QueuePlayerEngine { _ in StreamAddress(url: URL(filePath: "/")) }.canPlay(track)
    }
}
