import Foundation
import Synchronization

/// Time that only passes when a test says so.
final class ManualTime: Sendable {
    private struct State {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var sleepers: [UUID: (end: Date, wake: AsyncStream<Never>.Continuation)] = [:]
        var pauses: [Duration] = []
    }

    private let state = Mutex(State())

    var now: Date { state.withLock { $0.now } }
    /// How long somebody wanted to sleep, each time.
    var pauses: [Duration] { state.withLock { $0.pauses } }
    /// How many sleep right now.
    var sleeperCount: Int { state.withLock { $0.sleepers.count } }

    func sleep(_ duration: Duration) async throws {
        let (sleep, wake) = AsyncStream<Never>.makeStream()
        let id = UUID()
        state.withLock {
            $0.pauses.append(duration)
            $0.sleepers[id] = ($0.now + TimeInterval(duration.components.seconds), wake)
        }
        defer { state.withLock { _ = $0.sleepers.removeValue(forKey: id) } }
        // Ends when the time is over, and when the task is canceled.
        for await _ in sleep {}
        try Task.checkCancellation()
    }

    func pass(_ seconds: TimeInterval) {
        let due = state.withLock { state in
            state.now += seconds
            return state.sleepers.values.filter { $0.end <= state.now }
        }
        for sleeper in due { sleeper.wake.finish() }
    }
}
