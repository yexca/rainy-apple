import Foundation
import RainyPlayer
import Synchronization

/// What one test keeps on the disk. A suite asks for it with `.ownDirectory`, which also removes it.
///
/// A queue is written a moment after it changed, and the answer to a request changes it once more. Both can come when
/// the test is over, and would bring back a directory that was only removed.
final class TestDirectory: Sendable {
    /// Of the test that is running.
    @TaskLocal static var current: TestDirectory?

    static var url: URL { required.url }
    static func archive(in directory: URL) -> any QueueArchive { required.archive(in: directory) }

    private static var required: TestDirectory {
        guard let current else { preconditionFailure("The suite has no .ownDirectory") }
        return current
    }

    private struct State {
        var archives: [QueueFileArchive] = []
        var isClosed = false
    }

    private let url = URL.temporaryDirectory.appending(path: "RainyTests-\(UUID().uuidString)")
    private let state = Mutex(State())

    private func archive(in directory: URL) -> any QueueArchive {
        let archive = QueueFileArchive(directory: directory)
        state.withLock { $0.archives.append(archive) }
        return ClosableArchive(archive: archive, directory: self)
    }

    /// Nothing is written after this.
    func remove() async {
        let archives = state.withLock { state in
            state.isClosed = true
            return state.archives
        }
        for archive in archives { await archive.flush() }
        try? FileManager.default.removeItem(at: url)
    }

    fileprivate func unlessClosed(_ save: () -> Void) {
        state.withLock { if !$0.isClosed { save() } }
    }
}

private struct ClosableArchive: QueueArchive {
    let archive: QueueFileArchive
    let directory: TestDirectory

    func load() async -> ArchivedQueue? { await archive.load() }
    func save(_ queue: ArchivedQueue) { directory.unlessClosed { archive.save(queue) } }
    func save(_ place: ArchivedPlace) { directory.unlessClosed { archive.save(place) } }
    func flush() async { await archive.flush() }
    func clear() async { await archive.clear() }
}
