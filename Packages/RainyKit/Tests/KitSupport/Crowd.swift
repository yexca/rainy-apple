import Foundation

/// Lets only a few tests run at a time. They share the main actor and wait for each other's work, but their limits, and
/// those of the requests they make, are in real time. With all of them at once, a slow machine is late for most.
actor Crowd {
    /// Of all tests in the process.
    static let shared = Crowd(places: min(max(ProcessInfo.processInfo.activeProcessorCount, 2), 8))

    private var places: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []

    private init(places: Int) { self.places = places }

    /// Runs a test once there is a place for it.
    nonisolated func admit(_ test: @Sendable () async throws -> Void) async throws {
        await enter()
        defer { await leave() }
        try await test()
    }

    private func enter() async {
        if places > 0 { places -= 1 } else { await withCheckedContinuation { waiting.append($0) } }
    }

    private func leave() {
        if waiting.isEmpty { places += 1 } else { waiting.removeFirst().resume() }
    }
}
