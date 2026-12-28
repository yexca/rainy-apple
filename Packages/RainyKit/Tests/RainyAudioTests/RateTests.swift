import AVFoundation
import LoopbackServer
import RainyPlayer
import Testing
@testable import RainyAudio

/// How fast a load plays.
@Suite(.uncrowded)
@MainActor
struct RateTests {
    /// Whether so many seconds of the file pass in one second. A busy machine can spoil a measurement, so there are up
    /// to three.
    private func plays(_ rig: Rig, at rate: Double, within tolerance: Double = 0.15) async throws -> Bool {
        for _ in 1...3 {
            let (begin, first) = (ContinuousClock.now, rig.player.currentTime().seconds)
            try await Task.sleep(for: .seconds(1))
            let passed = rig.player.currentTime().seconds - first
            if near(passed / ((ContinuousClock.now - begin) / .seconds(1)), rate, within: tolerance) { return true }
        }
        return false
    }

    private func at(_ rate: Double, _ request: LoadRequest) -> LoadRequest {
        var request = request
        request.rate = rate
        return request
    }

    @Test(arguments: [LoadRequest.original(), .transcode(fileDuration: 20)], [0.75, 2])
    func `a load plays at its rate`(request: LoadRequest, rate: Double) async throws {
        let rig = Rig(try await Music(seconds: 20).server())
        rig.load(at(rate, request))
        try await rig.next(.playing)
        #expect(try await plays(rig, at: rate))
        let before = rig.log.count
        rig.call { $0.seek(to: 10) }
        try await rig.expect(.playing, after: before, at: 10)
        #expect(try await plays(rig, at: rate))
        #expect(!rig.states.contains { Rig.Kind.stalled.matches($0) })
    }

    @Test func `a transcode that runs out of data goes on at its rate`() async throws {
        let stream = try await Sound.adts.data(seconds: 20)
        let isDry = Gate()
        let server = try await LoopbackServer { request, reply in
            try await reply.begin(headers: ["Content-Type": Sound.adts.type])
            try await reply.write(stream.prefix(stream.count / 4))
            await isDry.pass()
            try await reply.write(stream.dropFirst(stream.count / 4))
        }
        let rig = Rig(server)
        rig.load(at(2, .transcode(fileDuration: 20)))
        try await rig.next(.playing)
        try await rig.next(.stalled)
        let before = rig.log.count
        await isDry.open()
        try await rig.next(.playing, after: before)
        #expect(try await plays(rig, at: 2, within: 0.3))
        #expect(!rig.states.contains { $0.failure != nil }, "\(rig.states)")
    }

    @Test(arguments: [LoadRequest.original(), .transcode(fileDuration: 20)])
    func `another rate counts at once`(request: LoadRequest) async throws {
        let rig = Rig(try await Music(seconds: 20).server())
        rig.load(request)
        try await rig.next(.playing)
        rig.call { $0.setRate(2, for: LoadTicket(number: 1)) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(try await plays(rig, at: 2))
        #expect(rig.states.count == 1, "\(rig.states)")
    }

    @Test(arguments: [LoadRequest.original(), .transcode(fileDuration: 20)])
    func `another rate does not start what is paused`(request: LoadRequest) async throws {
        let rig = Rig(try await Music(seconds: 20).server())
        rig.load(request)
        try await rig.next(.playing)
        rig.call { $0.pause() }
        rig.call { $0.setRate(2, for: LoadTicket(number: 1)) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(rig.player.rate == 0)
        let before = rig.log.count
        rig.call { $0.play() }
        try await rig.next(.playing, after: before)
        #expect(try await plays(rig, at: 2))
    }

    @Test func `what follows plays at its own rate`() async throws {
        let rig = Rig(try await Music(seconds: 5).server())
        rig.load(at(2, .original(1)))
        rig.preload(.original(2, "b"))
        try await rig.expect(.ended, of: 1, at: 5)
        try await rig.next(.playing, of: 2)
        #expect(try await plays(rig, at: 1, within: 0.1))
    }

    @Test func `a rate that changes late leaves what follows alone`() async throws {
        let rig = Rig(try await Music(seconds: 5).server())
        rig.load(.original(1))
        rig.preload(.original(2, "b"))
        try await rig.next(.playing, of: 1)
        rig.call { $0.setRate(2, for: LoadTicket(number: 1)) }
        try await rig.expect(.ended, of: 1, at: 5)
        try await rig.next(.playing, of: 2)
        #expect(try await plays(rig, at: 1, within: 0.1))
        #expect(rig.states.count == 3, "\(rig.states)")
    }
}
