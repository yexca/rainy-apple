import Foundation
import RainyAPI
import RainyStore

/// The last answers of the server, for pages that are opened while it is away. What is kept is up to whoever asks; the
/// rules are in `docs/offline.md`.
@MainActor
final class LastAnswers {
    private let store: Task<AccountStore, Never>
    /// The last thing that was given to the database. One waits for the other, because the latest answer counts.
    private var writing: Task<Void, Never>?

    init(in store: Task<AccountStore, Never>) { self.store = store }

    func answer<Response>(to endpoint: Endpoint<Response>) async -> Response? {
        await writing?.value
        let request = endpoint.key
        guard let snapshot = try? await store.value.snapshot(of: request) else { return nil }
        if let answer = await Self.read(snapshot, of: endpoint) { return answer }
        // It is from another version of the app. By now, there may be a new one.
        write { try await $0.removeSnapshot(of: request, savedAt: snapshot.savedAt) }
        return nil
    }

    /// Reading a long list would hold up the main actor.
    @concurrent
    private static func read<Response>(_ snapshot: Snapshot, of endpoint: Endpoint<Response>) async -> Response? {
        endpoint.read(snapshot.content)
    }

    /// - Parameter isPinned: It belongs to something that is downloaded.
    func keep<Response>(_ answer: Data, to endpoint: Endpoint<Response>, isPinned: Bool) {
        write { [request = endpoint.key] store in
            // What is in memory only would be gone when it is needed.
            guard store.isLasting else { return }
            try await store.saveSnapshot(answer, of: request, isPinned: isPinned)
        }
    }

    func remove<Response>(_ endpoint: Endpoint<Response>) {
        write { [request = endpoint.key] in try await $0.removeSnapshot(of: request) }
    }

    /// Returns when nothing is written any more.
    func close() async { await writing?.value }

    /// A page does without what cannot be written.
    private func write(_ work: @escaping @Sendable (AccountStore) async throws -> Void) {
        writing = Task { [store, writing] in
            await writing?.value
            try? await work(store.value)
        }
    }
}
