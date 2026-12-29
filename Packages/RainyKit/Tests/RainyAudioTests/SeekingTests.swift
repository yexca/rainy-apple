import LoopbackServer
import RainyPlayer
import Testing
@testable import RainyAudio

@Suite(.uncrowded)
@MainActor
struct SeekingTests {
    @Test func `an original is sought while it plays`() async throws {
        let rig = Rig(try await Music(seconds: 20).server())
        rig.load(.original())
        try await rig.next(.playing)
        let before = rig.log.count
        rig.call { $0.seek(to: 15) }
        try await rig.expect(.playing, after: before, from: 15)
        try await Task.sleep(for: .milliseconds(500))
        // The buffer can be empty for a moment after a seek, which is reported.
        let moves = rig.log.dropFirst(before).filter { $0.signal != .received }
        #expect(moves.allSatisfy { rig.goesOn($0, from: 15) }, "\(rig.states)")
    }

    @Test(arguments: [LoadRequest.original(), .transcode()])
    func `a seek while paused stays paused`(request: LoadRequest) async throws {
        let rig = Rig(try await Music(seconds: 20).server())
        rig.load(request)
        try await rig.next(.playing)
        rig.call { $0.pause() }
        rig.call { $0.seek(to: 15) }
        try await Task.sleep(for: .milliseconds(700))
        #expect(rig.states.count == 1)
        let before = rig.log.count
        rig.call { $0.play() }
        try await rig.expect(.playing, after: before, from: 15)
    }

    @Test func `the last of several seeks counts`() async throws {
        let rig = Rig(try await Music(seconds: 30).server())
        rig.load(.original())
        try await rig.next(.playing)
        let before = rig.log.count
        for time in [5.0, 12, 8, 25] { rig.call { $0.seek(to: time) } }
        try await rig.expect(.playing, after: before, from: 25)
        try await Task.sleep(for: .milliseconds(500))
        // The buffer can be empty for a moment after a seek, which is reported.
        let moves = rig.log.dropFirst(before).filter { $0.signal != .received }
        #expect(moves.allSatisfy { rig.goesOn($0, from: 25) }, "\(rig.states)")
    }

    @Test func `a seek during loading is where playback starts`() async throws {
        let rig = Rig(try await Music(seconds: 20).server())
        rig.load(.original())
        rig.call { $0.seek(to: 12) }
        try await rig.expect(.playing, from: 12)
    }

    @Test(arguments: [false, true])
    func `a seek to where nothing is buffered waits for data`(isPausedMeanwhile: Bool) async throws {
        var wait = try await waitAfterSeek(isPausedMeanwhile: isPausedMeanwhile)
        // On a busy machine a report can come late. A seek that does not wait shows every time.
        for _ in 1...2 where wait.stall >= .milliseconds(700) || !near(wait.position, 50) {
            wait = try await waitAfterSeek(isPausedMeanwhile: isPausedMeanwhile)
        }
        // Whatever asks the item for its time while it waits blocks the main actor until there is data.
        #expect(wait.stall < .milliseconds(700))
        // Left alone, the item's clock runs for more than a second while there is nothing to hear.
        #expect(near(wait.position, 50), "\(wait.position)")
    }

    /// Seeks to 50 seconds. Returns how long it takes until the stall is reported, and where the sound is after it.
    private func waitAfterSeek(isPausedMeanwhile: Bool) async throws -> (stall: Duration, position: Double) {
        // Little faster than the sound.
        let rig = Rig(try await Music(seconds: 60, pace: 120_000).server())
        rig.load(.original())
        try await rig.next(.playing)
        let before = rig.log.count
        rig.call { $0.seek(to: 50) }
        if isPausedMeanwhile {
            rig.call { $0.pause() }
            try await Task.sleep(for: .milliseconds(300))
            #expect(rig.log.count == before)
            rig.call { $0.play() }
        }
        let begin = ContinuousClock.now
        let stalled = try await rig.next(.stalled, after: before)
        #expect(stalled.signal == .stalled(at: 50))
        try await rig.next(.received, after: before)
        let playing = try await rig.next(.playing, after: before)
        return (stalled.time - begin, try #require(playing.signal.position))
    }

    @Test func `a transcode is sought within what has arrived`() async throws {
        let server = try await Music(seconds: 30).server()
        let rig = Rig(server)
        rig.load(.transcode(from: 10))
        try await rig.next(.playing)
        let requests = server.requests.count
        let before = rig.log.count
        rig.call { $0.seek(to: 25) }
        try await rig.expect(.playing, after: before, from: 25)
        #expect(server.requests.count == requests)
    }

    @Test(arguments: [2.0, 100])
    func `a transcode is requested again for what has not arrived`(target: Double) async throws {
        let server = try await Music(seconds: 120, pace: 24_000).server()
        let rig = Rig(server)
        rig.load(.transcode(from: 10))
        try await rig.next(.playing)
        let before = rig.log.count
        rig.call { $0.seek(to: target) }
        try await rig.expect(.playing, after: before, from: target)
        #expect(server.streams.last == "/live/a@\(target)")
    }

    @Test func `a paused transcode is not requested again before it plays`() async throws {
        let server = try await Music(seconds: 120, pace: 24_000).server()
        let rig = Rig(server)
        rig.load(.transcode())
        try await rig.next(.playing)
        rig.call { $0.pause() }
        let requests = server.requests.count
        for time in [50.0, 100, 80] { rig.call { $0.seek(to: time) } }
        try await Task.sleep(for: .milliseconds(700))
        #expect(server.requests.count == requests)
        let before = rig.log.count
        rig.call { $0.play() }
        try await rig.expect(.playing, after: before, from: 80)
        #expect(Set(server.streams) == ["/live/a@0.0", "/live/a@80.0"])
    }
}
