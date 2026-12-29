import AVFoundation
import LoopbackServer
import RainyPlayer
import Synchronization
import Testing
@testable import RainyAudio

/// What follows the current load.
@Suite(.uncrowded)
@MainActor
struct SequenceTests {
    @Test(arguments: [LoadRequest.original(2, "b"), .transcode(2, "b")])
    func `a preload plays by itself after the current load`(next: LoadRequest) async throws {
        let server = try await Music(sound: .flac, seconds: 3).server()
        let rig = Rig(server)
        rig.load(.original(1))
        try await rig.next(.playing, of: 1)
        rig.preload(next)
        let ended = try await rig.expect(.ended, of: 1, at: 3)
        let playing = try await rig.expect(.playing, of: 2, from: 0, following: 3)
        #expect(playing.time >= ended.time)
        try await rig.next(.ended, of: 2)
        #expect(rig.states.count == 4)
    }

    @Test(arguments: [LoadRequest.original(2, "b"), .transcode(2, "b")])
    func `a preload is buffered before its turn`(next: LoadRequest) async throws {
        var gap = try await measureGap(before: next)
        // The server alone takes a second. On a busy machine a report can come late, but not every time.
        for _ in 1...2 where gap >= .milliseconds(800) { gap = try await measureGap(before: next) }
        #expect(gap < .milliseconds(800))
    }

    /// Returns how long it is silent before a load whose first requests are answered slowly.
    private func measureGap(before next: LoadRequest) async throws -> Duration {
        let music = Music(seconds: 5)
        // The two bytes that AVFoundation tries first, and the sound. A busy machine may ask for that in many parts.
        let slow = Mutex(2)
        let server = try await LoopbackServer { request, reply in
            if request.path.hasSuffix("b"), slow.withLock({ $0 -= 1; return $0 >= 0 }) {
                try await Task.sleep(for: .seconds(1))
            }
            try await music.serve(request, reply)
        }
        let rig = Rig(server)
        rig.load(.original(1))
        rig.preload(next)
        let ended = try await rig.next(.ended, of: 1)
        return try await rig.next(.playing, of: 2).time - ended.time
    }

    @Test(arguments: [LoadRequest.original(2, "b"), .transcode(2, "b")])
    func `without its preload the current load ends in silence`(next: LoadRequest) async throws {
        let rig = Rig(try await Music(seconds: 3).server())
        rig.load(.original(1))
        try await rig.next(.playing, of: 1)
        rig.preload(next)
        try await Task.sleep(for: .milliseconds(500))
        rig.call { $0.cancelPreload() }
        try await rig.next(.ended, of: 1)
        try await Task.sleep(for: .milliseconds(500))
        #expect(rig.signals(2).isEmpty)
        #expect(rig.states.count == 2, "\(rig.states)")
        #expect(rig.player.items().isEmpty)
    }

    @Test func `a later preload replaces an earlier one`() async throws {
        let rig = Rig(try await Music(seconds: 2).server())
        rig.load(.original(1))
        rig.preload(.original(2, "b"))
        rig.preload(.original(3, "c", from: 1))
        try await rig.expect(.playing, of: 3, from: 1, following: 2)
        try await rig.next(.ended, of: 3)
        #expect(rig.signals(2).isEmpty)
    }

    @Test func `a preload that fails leaves the current load alone`() async throws {
        let music = Music(seconds: 5)
        let server = try await LoopbackServer { request, reply in
            guard request.path == "/raw/a" else { return try await reply.send(404) }
            try await music.serve(request, reply)
        }
        let rig = Rig(server)
        rig.load(.original(1))
        try await rig.next(.playing, of: 1)
        rig.preload(.original(2, "b", from: 7))
        #expect(try await rig.next(.failed, of: 2).signal == .failed(.missing, at: 7))
        try await rig.expect(.ended, of: 1, at: 5)
        #expect(rig.states.count == 3)
    }

    @Test func `nothing goes on by itself after the current load failed`() async throws {
        let rig = Rig(try await Music(seconds: 2).server())
        rig.load(.transcode(1, fileDuration: 10))
        rig.preload(.original(2, "b"))
        try await rig.next(.failed, of: 1)
        #expect(rig.player.items().isEmpty)
        try await Task.sleep(for: .milliseconds(500))
        #expect(rig.signals(2).isEmpty)
    }

    /// The queue player leaves an item it has buffered stuck at its start when the one before was paused and then
    /// sought.
    @Test func `the preload plays after a pause and a seek`() async throws {
        let rig = Rig(try await Music(seconds: 10).server())
        rig.load(.original(1))
        rig.preload(.original(2, "b"))
        try await rig.next(.playing, of: 1)
        try await Task.sleep(for: .seconds(1))
        rig.call { $0.pause() }
        try await Task.sleep(for: .milliseconds(300))
        rig.call { $0.play() }
        try await Task.sleep(for: .milliseconds(500))
        rig.call { $0.seek(to: 8) }
        let ended = try await rig.next(.ended, of: 1)
        let playing = try await rig.expect(.playing, of: 2, from: 0, following: 2)
        #expect(playing.time - ended.time < .seconds(2))
    }

    @Test func `a preload that got stuck can still go on into the next segment`() async throws {
        let rig = Rig(try await Music(seconds: 10).server())
        rig.load(.original(1))
        rig.preload(.original(2, "b", to: 3))
        try await rig.next(.playing, of: 1)
        try await Task.sleep(for: .seconds(1))
        rig.call { $0.pause() }
        try await Task.sleep(for: .milliseconds(300))
        rig.call { $0.play() }
        try await Task.sleep(for: .milliseconds(500))
        rig.call { $0.seek(to: 8) }
        try await rig.next(.ended, of: 1)
        rig.preload(.original(3, "b", from: 3, to: 5))
        try await rig.expect(.playing, of: 2, from: 0, following: 2)
        try await rig.expect(.ended, of: 2, at: 3, within: 0.1)
        try await rig.expect(.playing, of: 3, from: 3, following: 5)
        try await rig.expect(.ended, of: 3, at: 5, within: 0.1)
    }

    // MARK: - Songs inside a file

    @Test(arguments: [LoadRequest.original(from: 2, to: 3.5), .transcode(from: 2, to: 3.5, fileDuration: 20)])
    func `a segment starts and ends inside the file`(request: LoadRequest) async throws {
        let rig = Rig(try await Music(sound: .flac, seconds: 20).server())
        rig.load(request)
        try await rig.expect(.playing, from: 2)
        try await rig.expect(.ended, at: 3.5, within: 0.1)
        // The player takes the item out by itself, a moment later.
        try await rig.wait(for: "an empty queue") { rig.player.items().isEmpty }
    }

    @Test(arguments: [
        [LoadRequest.original(1, from: 1, to: 3), .original(2, from: 3, to: 5)],
        [.transcode(1, from: 1, to: 3, fileDuration: 20), .transcode(2, from: 3, to: 5, fileDuration: 20)],
    ])
    func `the next segment of the same file goes on without a gap`(requests: [LoadRequest]) async throws {
        var drifts: [Double] = []
        // On a busy machine the sound can be interrupted by itself. A gap between the segments is there every time.
        while drifts.count < 3, drifts.last ?? 1 >= 0.06 { drifts.append(try await drift(over: requests)) }
        #expect(try #require(drifts.last) < 0.06, "\(drifts)")
    }

    /// Plays two segments, and compares the item's clock with the wall clock: an interruption of the sound shows as a
    /// jump. Returns how far they moved apart.
    private func drift(over requests: [LoadRequest]) async throws -> Double {
        let server = try await Music(sound: .flac, seconds: 20).server()
        let rig = Rig(server)
        rig.load(requests[0])
        try await rig.next(.playing, of: 1)
        let item = rig.player.currentItem
        rig.preload(requests[1])

        try await Task.sleep(for: .milliseconds(300))
        var offsets: [Double] = []
        let begin = ContinuousClock.now
        try await rig.wait(for: "the second song to play for a while") {
            let clock = rig.readClock()
            offsets.append(clock.position - (clock.time - begin) / .seconds(1))
            return rig.log.last.map { $0.ticket == 2 && .now - $0.time > .milliseconds(700) } ?? false
        }
        #expect(rig.player.currentItem === item)
        // Every item begins with two bytes. Later requests are up to AVFoundation, which makes many on a busy machine.
        #expect(server.requests.count { $0.headers["range"] == "bytes=0-1" } == 1)

        #expect(rig.states.count == 3)
        #expect(rig.signals(1).last == .ended(at: 3))
        try await rig.expect(.playing, of: 2, from: 3, following: 2)
        try await rig.expect(.ended, of: 2, at: 5, within: 0.1)
        return try #require(offsets.max()) - #require(offsets.min())
    }

    @Test func `the last segment goes on to the end of the file`() async throws {
        let rig = Rig(try await Music(seconds: 4).server())
        rig.load(.original(1, from: 1, to: 2.5))
        rig.preload(.original(2, from: 2.5))
        try await rig.expect(.ended, of: 1, at: 2.5)
        try await rig.expect(.ended, of: 2, at: 4)
    }

    @Test func `a segment ends in silence when the next one is canceled`() async throws {
        let rig = Rig(try await Music(seconds: 20).server())
        rig.load(.original(1, from: 1, to: 3))
        try await rig.next(.playing, of: 1)
        rig.preload(.original(2, from: 3, to: 5))
        try await Task.sleep(for: .milliseconds(300))
        rig.call { $0.cancelPreload() }
        try await rig.expect(.ended, of: 1, at: 3, within: 0.1)
        let quiet = rig.log.count
        try await Task.sleep(for: .milliseconds(500))
        #expect(rig.log.count == quiet, "\(rig.states)")
        #expect(rig.player.items().isEmpty)
    }

    /// The second is too close to the end for the next segment to go on in the same item.
    @Test(arguments: [1.2, 2.55])
    func `segments still follow each other after a seek`(target: Double) async throws {
        var (rig, before) = try await playSegments(seekingTo: target)
        // On a busy machine the rest of the first one can be over before it is reported, but not every time.
        for _ in 1...2 where rig.signals(1).count(where: Rig.Kind.playing.matches) < 2 {
            (rig, before) = try await playSegments(seekingTo: target)
        }
        try await rig.expect(.playing, of: 1, after: before, from: target)
        try await rig.expect(.ended, of: 1, at: 3, within: 0.1)
        try await rig.expect(.playing, of: 2, from: 3, following: 3 - target)
        try await rig.expect(.ended, of: 2, at: 4, within: 0.1)
    }

    /// Seeks while the first of two segments plays, and waits for the end of the second. Returns also how much was
    /// reported before the seek.
    private func playSegments(seekingTo target: Double) async throws -> (Rig, before: Int) {
        let rig = Rig(try await Music(seconds: 20).server())
        rig.load(.original(1, from: 1, to: 3))
        try await rig.next(.playing, of: 1)
        rig.preload(.original(2, from: 3, to: 4))
        try await Task.sleep(for: .milliseconds(800))
        let before = rig.log.count
        rig.call { $0.seek(to: target) }
        try await rig.next(.ended, of: 2)
        return (rig, before)
    }

    @Test func `a segment that does not follow is loaded by itself`() async throws {
        let rig = Rig(try await Music(seconds: 20).server())
        rig.load(.original(1, from: 1, to: 2.5))
        rig.preload(.original(2, from: 10, to: 11))
        try await rig.expect(.ended, of: 1, at: 2.5, within: 0.1)
        try await rig.expect(.playing, of: 2, from: 10, following: 1.5)
        try await rig.expect(.ended, of: 2, at: 11, within: 0.1)
    }
}
