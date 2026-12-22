import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

struct QueueFileArchiveTests {
    private func withDirectory(_ body: (URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "RainyPlayerTests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(directory)
    }

    private func files(in directory: URL) -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
    }

    /// Nothing is written before `flush()`.
    private func archive(_ directory: URL) -> QueueFileArchive {
        QueueFileArchive(directory: directory, delay: .seconds(3600))
    }

    @Test func theQueueReadsBackTheSame() async throws {
        try await withDirectory { directory in
            let entries = songs("a", "b") + [suggestion("c"), song(), station()]
            let place = ArchivedPlace(entry: entries[1].id, position: 61.5, serverMarks: [
                QueueMark(serverQueue([track("a")], position: 5)),
            ])
            let archive = archive(directory)
            archive.save(ArchivedQueue(entries: entries, originalOrder: entries.map(\.id).reversed()))
            archive.save(place)
            await archive.flush()

            let expected = ArchivedQueue(entries: entries, originalOrder: entries.map(\.id).reversed(), place: place)
            #expect(await self.archive(directory).load() == expected)
        }
    }

    @Test func aNewPlaceDoesNotWriteTheQueueAgain() async throws {
        try await withDirectory { directory in
            let archive = archive(directory)
            let entry = songs("a")[0]
            for position in 1...100 {
                archive.save(ArchivedPlace(entry: entry.id, position: Double(position), serverMarks: []))
            }
            await archive.flush()
            #expect(files(in: directory) == ["place.json"])
            #expect(await archive.load() == nil)

            archive.save(ArchivedQueue(entries: [entry], originalOrder: nil))
            await archive.flush()
            #expect(await archive.load()?.place?.position == 100)
        }
    }

    @Test func changesAreWrittenWithoutBeingAskedTo() async throws {
        try await withDirectory { directory in
            let archive = QueueFileArchive(directory: directory, delay: .zero)
            archive.save(ArchivedQueue(entries: songs("a"), originalOrder: nil))
            await until { files(in: directory) == ["queue.json"] }
        }
    }

    @Test func clearingRemovesEverythingAlsoWhatWaits() async throws {
        try await withDirectory { directory in
            let archive = archive(directory)
            archive.save(ArchivedQueue(entries: songs("a"), originalOrder: nil))
            await archive.flush()
            archive.save(ArchivedQueue(entries: songs("b"), originalOrder: nil))
            await archive.clear()
            #expect(files(in: directory) == [])
            #expect(await archive.load() == nil)

            archive.save(ArchivedQueue(entries: songs("c"), originalOrder: nil))
            await archive.flush()
            #expect(await archive.load()?.entries.names == ["c"])
        }
    }

    @Test(arguments: ["", "{", #"{"entries": [{"id": 5}]}"#])
    func anUnreadableQueueCountsAsNone(content: String) async throws {
        try await withDirectory { directory in
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(content.utf8).write(to: directory.appending(path: "queue.json"))
            #expect(await archive(directory).load() == nil)
        }
    }

    @Test func aDirectoryThatCannotBeWrittenIsNoReasonToStop() async {
        let archive = archive(URL(filePath: "/dev/null/nowhere"))
        archive.save(ArchivedQueue(entries: songs("a"), originalOrder: nil))
        await archive.flush()
        #expect(await archive.load() == nil)
    }
}
