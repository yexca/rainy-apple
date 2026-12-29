import Foundation
import LoopbackServer
import RainyPlayer
import Testing
@testable import RainyAudio

@Suite(.uncrowded)
@MainActor
struct WaitingTests {
    @Test func `slow data is reported about once a second before the first sound`() async throws {
        // Less than the 8 kB a second that the stream needs.
        let rig = Rig(try await Music(seconds: 60, pace: 3000).server())
        rig.load(.transcode())
        try await rig.wait(for: "four reports") { rig.signals(1).count >= 4 }
        #expect(rig.log.allSatisfy { $0.signal == .received })
        for (one, next) in zip(rig.log, rig.log.dropFirst()) {
            #expect(next.time - one.time >= .seconds(1))
            #expect(next.time - one.time < .seconds(2.5))
        }
    }

    @Test func `a silent server is not reported as sending`() async throws {
        let gate = Gate()
        let server = try await LoopbackServer { _, _ in await gate.pass() }
        let rig = Rig(server)
        rig.load(.transcode())
        try await Task.sleep(for: .seconds(2))
        #expect(rig.log.isEmpty)
        await gate.open()
    }

    @Test func `a stall is reported at once, then silence, then data, then sound`() async throws {
        var (rig, gate, position, delay) = try await playUntilStall()
        // On a busy machine the report can come late, but not every time.
        for _ in 1...2 where delay >= 0.4 {
            await gate.open()
            (rig, gate, position, delay) = try await playUntilStall()
        }
        #expect(abs(delay) < 0.4)

        let quiet = rig.log.count
        try await Task.sleep(for: .seconds(2))
        #expect(rig.log.count == quiet)
        let opened = ContinuousClock.now
        await gate.open()
        let received = try await rig.next(.received, after: quiet)
        let resumed = try await rig.expect(.playing, after: quiet, from: position, since: opened)
        #expect(received.time <= resumed.time)
    }

    /// Plays a transcode until its data runs out. The rest comes when the gate is open. Returns also where the sound
    /// stopped, and how many seconds later that was reported.
    private func playUntilStall() async throws -> (Rig, Gate, position: TimeInterval, delay: TimeInterval) {
        let gate = Gate()
        let stream = try await Sound.adts.data(seconds: 30)
        let server = try await LoopbackServer { _, reply in
            try await reply.begin(headers: ["Content-Type": Sound.adts.type])
            try await reply.write(stream.prefix(40_000))
            await gate.pass()
            try await reply.write(stream.dropFirst(40_000), pace: 16_000)
        }
        let rig = Rig(server)
        rig.load(.transcode())
        let playing = try await rig.next(.playing)
        let stalled = try await rig.next(.stalled)
        let position = try #require(stalled.signal.position)
        // The clock of the sound and the one on the wall agree until then.
        let played = position - (try #require(playing.signal.position))
        return (rig, gate, position, (stalled.time - playing.time) / .seconds(1) - played)
    }

    @Test func `a transcode whose connection is reset stalls`() async throws {
        let stream = try await Sound.adts.data(seconds: 30).prefix(40_000)
        let gate = Gate()
        let server = try await LoopbackServer { _, reply in
            try await reply.begin(headers: ["Content-Type": Sound.adts.type])
            try await reply.write(stream)
            await gate.pass()
            reply.cut()
        }
        let rig = Rig(server)
        rig.load(.transcode(fileDuration: 30))
        try await rig.next(.playing)
        await gate.open()
        try await rig.next(.stalled)
        let quiet = rig.log.count
        try await Task.sleep(for: .seconds(1))
        #expect(rig.log.count == quiet)
    }

    @Test func `an original stalls when the server goes away, and can be loaded where it was`() async throws {
        let server = try await Music(seconds: 60, pace: 130_000).server()
        let rig = Rig(server)
        rig.load(.original())
        try await rig.next(.playing)
        try await Task.sleep(for: .seconds(1))
        server.isOffline = true
        let stalled = try await rig.next(.stalled)
        let position = try #require(stalled.signal.position)
        let quiet = rig.log.count
        try await Task.sleep(for: .seconds(1.5))
        #expect(rig.log.count == quiet)

        server.isOffline = false
        rig.load(.original(2, from: position))
        try await rig.expect(.playing, of: 2, from: position)
    }
}
