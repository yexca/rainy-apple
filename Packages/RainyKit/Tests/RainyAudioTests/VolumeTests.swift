import LoopbackServer
import RainyPlayer
import Testing
@testable import RainyAudio

struct RampTests {
    @Test func `a ramp moves in a straight line and stays where it arrives`() {
        let begin = ContinuousClock.now
        var ramp = Ramp(1)
        ramp.move(to: 0.5, over: 2, at: begin)
        #expect(ramp.value(at: begin) == 1)
        #expect(ramp.value(at: begin + .seconds(1)) == 0.75)
        #expect(ramp.isFinished(at: begin + .seconds(1)) == false)
        #expect(ramp.value(at: begin + .seconds(5)) == 0.5)
        #expect(ramp.isFinished(at: begin + .seconds(5)))
    }

    @Test func `a ramp can turn around on its way`() {
        let begin = ContinuousClock.now
        var ramp = Ramp(0)
        ramp.move(to: 1, over: 2, at: begin)
        ramp.move(to: 0, over: 1, at: begin + .seconds(1))
        #expect(ramp.value(at: begin + .seconds(1)) == 0.5)
        #expect(ramp.value(at: begin + .seconds(1.5)) == 0.25)
    }
}

@Suite(.uncrowded)
@MainActor
struct VolumeTests {
    @Test func `the volume is the engine's times the gain of the load`() async throws {
        let rig = Rig(try await Music(seconds: 5).server())
        rig.call { $0.setVolume(0.8, over: 0) }
        #expect(rig.player.volume == 0.8)
        rig.load(.original(gain: 0.5))
        #expect(rig.player.volume == 0.4)
        rig.call { $0.setGain(0.25, for: LoadTicket(number: 1), over: 0) }
        #expect(rig.player.volume == 0.2)
        rig.call { $0.setGain(1, for: LoadTicket(number: 9), over: 0) }
        #expect(rig.player.volume == 0.2)
    }

    @Test func `volume and gain move at the same time`() async throws {
        let rig = Rig(try await Music(seconds: 5).server())
        rig.load(.original())
        rig.call { $0.setVolume(0.5, over: 0.6) }
        rig.call { $0.setGain(0.5, for: LoadTicket(number: 1), over: 0.3) }
        var seen: [Float] = []
        try await rig.wait(for: "the end of both") {
            seen.append(rig.player.volume)
            return rig.player.volume == 0.25
        }
        #expect(seen == seen.sorted(by: >))
        #expect(Set(seen).count > 5)
    }

    @Test(arguments: [
        LoadRequest.original(2, "b", gain: 0.3), .original(2, from: 2, to: 3, gain: 0.3), .transcode(2, "b"),
    ])
    func `the next load brings its own gain`(next: LoadRequest) async throws {
        let rig = Rig(try await Music(seconds: 5).server())
        rig.load(.original(1, to: 2, gain: 0.8))
        let first = rig.player
        rig.preload(next)
        rig.call { $0.setGain(0.5, for: LoadTicket(number: 2), over: 0.4) }
        try await rig.next(.playing, of: 1)
        #expect(first.volume == 0.8)
        try await rig.next(.ended, of: 1)
        #expect(rig.player.volume == 0.5)
    }
}
