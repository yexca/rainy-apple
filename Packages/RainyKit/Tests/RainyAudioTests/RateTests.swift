import AVFoundation
import LoopbackServer
import RainyPlayer
import Testing
@testable import RainyAudio

/// How fast a load plays.
@Suite(.uncrowded)
@MainActor
struct RateTests {
    /// Checks that so many seconds of the file pass in one second. A busy machine can spoil a measurement, so there are
    /// up to three.
    private func expectRate(
        _ rate: Double, of rig: Rig, within tolerance: Double = 0.15, location: SourceLocation = #_sourceLocation
    ) async throws {
        var measured: [Double] = []
        for _ in 1...3 {
            let first = rig.readClock()
            try await Task.sleep(for: .seconds(1))
            let last = rig.readClock()
            measured.append((last.position - first.position) / ((last.time - first.time) / .seconds(1)))
            if near(measured.last, rate, within: tolerance) { return }
        }
        Issue.record("Not \(rate) but \(measured). \(rig.states)", sourceLocation: location)
    }

    private func at(_ rate: Double, _ request: LoadRequest) -> LoadRequest {
        var request = request
        request.rate = rate
        return request
    }

    @Test(arguments: [LoadRequest.original(), .transcode(fileDuration: 20)], [0.75, 2])
    func `a load plays at its rate`(request: LoadRequest, rate: Double) async throws {
        let server = try await Music(seconds: 20).server()
        var states: [EngineSignal] = []
        // On a busy machine the sound can stall by itself. With a rate that does not work it stalls every time.
        for _ in 1...3 {
            let rig = Rig(server)
            rig.load(at(rate, request))
            try await rig.next(.playing)
            try await expectRate(rate, of: rig)
            let before = rig.log.count
            let sought = ContinuousClock.now
            rig.call { $0.seek(to: 10) }
            try await rig.expectPlaying(from: 10, since: sought, at: rate, after: before)
            try await expectRate(rate, of: rig)
            states = rig.states
            // The seek itself is reported when it takes longer than a moment.
            if states.allSatisfy({ !Rig.Kind.stalled.matches($0) || $0 == .stalled(at: 10) }) { return }
        }
        Issue.record("It stalled each time, at last with \(states)")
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
        try await expectRate(2, of: rig, within: 0.3)
        #expect(!rig.states.contains { $0.failure != nil }, "\(rig.states)")
    }

    @Test(arguments: [LoadRequest.original(), .transcode(fileDuration: 20)])
    func `another rate counts at once`(request: LoadRequest) async throws {
        let rig = Rig(try await Music(seconds: 20).server())
        rig.load(request)
        try await rig.next(.playing)
        rig.call { $0.setRate(2, for: LoadTicket(number: 1)) }
        try await Task.sleep(for: .milliseconds(300))
        try await expectRate(2, of: rig)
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
        try await expectRate(2, of: rig)
    }

    /// A transcode does that by itself when it is told to be faster right after its start.
    @Test(arguments: [LoadRequest.original(), .transcode(fileDuration: 20)])
    func `a rate that the player drops is set again`(request: LoadRequest) async throws {
        let rig = Rig(try await Music(seconds: 20).server())
        rig.load(at(2, request))
        try await rig.next(.playing)
        rig.player.rate = 1
        try await rig.wait(for: "the rate") { rig.player.rate == 2 }
        try await expectRate(2, of: rig)
    }

    /// Now and then a transcode stands still after that.
    @Test(arguments: [LoadRequest.original(), .transcode(fileDuration: 20)])
    func `quick changes of the rate end with the last one`(request: LoadRequest) async throws {
        let rig = Rig(try await Music(seconds: 20).server())
        rig.load(at(2, request))
        try await rig.next(.playing)
        for rate in [1.0, 2, 1, 2] {
            try await Task.sleep(for: .milliseconds(100))
            rig.call { $0.setRate(rate, for: LoadTicket(number: 1)) }
        }
        try await expectRate(2, of: rig)
    }

    @Test func `what follows plays at its own rate`() async throws {
        let rig = Rig(try await Music(seconds: 5).server())
        rig.load(at(2, .original(1)))
        rig.preload(.original(2, "b"))
        try await rig.expect(.ended, of: 1, at: 5)
        try await rig.next(.playing, of: 2)
        try await expectRate(1, of: rig, within: 0.1)
    }

    @Test func `a rate that changes late leaves what follows alone`() async throws {
        let rig = Rig(try await Music(seconds: 5).server())
        rig.load(.original(1))
        rig.preload(.original(2, "b"))
        try await rig.next(.playing, of: 1)
        rig.call { $0.setRate(2, for: LoadTicket(number: 1)) }
        try await rig.expect(.ended, of: 1, at: 5)
        try await rig.next(.playing, of: 2)
        try await expectRate(1, of: rig, within: 0.1)
        #expect(rig.states.count == 3, "\(rig.states)")
    }
}
