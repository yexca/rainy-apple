import Foundation
import RainyAPI
import RainyModel
import RainyStore

/// Getting the files.
extension Downloads {
    private static let transferLimit = 2
    /// Bytes that stay free on the device.
    private static let reserve: Int64 = 1_000_000_000

    func startTransfers() {
        while mayDownload == true, running.count < Self.transferLimit, let song = takeNext() {
            running.append(song)
            update(song) { song in
                song.transfer = Task { [weak self] in
                    await self?.transfer(song)
                    self?.end(song)
                }
            }
        }
    }

    /// The first one that waits. A song that failed twice in a row lets the others go first, so that a few bad files do
    /// not hold up the rest.
    private func takeNext() -> SongDownload? {
        guard !queue.isEmpty else { return nil }
        let index = queue.firstIndex { $0.strikes < 2 }
            ?? queue.indices.min { queue[$0].strikes < queue[$1].strikes }
        guard let index else { return nil }
        let song = queue.remove(at: index)
        waitingCount = queue.count
        return song
    }

    private func end(_ song: SongDownload) {
        running.removeAll { $0 === song }
        defer { startOverWhenDone() }
        guard isCurrent(song) else {
            song.transfer = nil
            return goOn()
        }
        update(song) { $0.transfer = nil }
        if song.record.state == .waiting { rebuildQueue() } else { countEnd() }
        goOn()
    }

    /// Whether 1 GB stays free with that much more on the disk. It is not in the way of a system that does not tell.
    private func hasRoom(for byteCount: Int64) -> Bool {
        guard let store, let free = freeByteCount(store) else { return true }
        return free - max(byteCount, 0) >= Self.reserve
    }

    private func transfer(_ song: SongDownload) async {
        guard let store else { return }
        let record = song.record
        let count = store.byteCount(of: record)
        guard hasRoom(for: (record.totalByteCount ?? song.track.size) - count) else { return hold(.noSpace) }
        song.show(count)
        let file = PartialFile(
            url: store.file(of: record), version: FileVersion(etag: record.etag, byteCount: record.totalByteCount)
        )
        do throws(DownloadError) {
            let size = try await client.download(
                song.id, to: file, size: song.track.size, usesCellular: usesCellular,
                onStart: { [weak self] in await self?.begin(song, record, $0) ?? false },
                onProgress: { count in Task { @MainActor in song.show(count) } }
            )
            guard isWanted(song, record) else { return }
            await finish(song, size)
        } catch {
            guard isWanted(song, record) else { return }
            let arrived = store.byteCount(of: record)
            song.show(arrived)
            // One that breaks off again and again still ends when a piece comes each time.
            if arrived > count {
                song.strikes = 0
                failures = 0
            }
            await handle(error, song, record)
        }
    }

    /// Whether this file is still to be had. The listener may have removed the song, and wanted it again since.
    private func isWanted(_ song: SongDownload, _ record: Download) -> Bool {
        isCurrent(song) && song.record.state == .waiting && store?.file(of: song.record) == store?.file(of: record)
    }

    /// The server told which version of the file comes. This is known before any of it is on the disk, so that nobody
    /// ever puts pieces of two versions together.
    private func begin(_ song: SongDownload, _ old: Download, _ version: FileVersion) async -> Bool {
        guard isWanted(song, old), let store else { return false }
        // It may still break off. Only a file that arrives ends a wait, or two that break off would do that for each other.
        if !isWaiting { answered() }
        // What the file says about itself is right, and what the library says may be old.
        guard hasRoom(for: (version.byteCount ?? song.track.size) - store.byteCount(of: song.record)) else {
            hold(.noSpace)
            return false
        }
        var record = song.record
        (record.etag, record.totalByteCount) = (version.etag, version.byteCount)
        guard record != song.record else { return true }
        song.record = record
        return await save(record).value
    }

    private func save(_ record: Download) -> Task<Bool, Never> {
        var edit = DownloadEdit()
        edit.downloads = [record]
        return write { [edit] in try await $0.apply(edit) }
    }

    /// The whole file is there.
    private func finish(_ song: SongDownload, _ byteCount: Int64) async {
        guard let store else { return }
        song.strikes = 0
        // The server does have files, so the others are worth a try.
        endWait()
        onAnswer()
        let part = song.record
        guard let suffix = await Self.suffix(of: store.file(of: part)) else { return fail(song, .unrecognized) }
        guard isWanted(song, part) else { return }
        // What changes about the song from now on is written after this.
        let finished = part.finished(as: suffix, byteCount: byteCount)
        song.record = finished
        let isSaved = await write { try await $0.finish(part, as: finished) }.value
        guard isCurrent(song) else { return }
        guard isSaved else { return song.record = part }
        withoutDetails.append(song)
        update(song) { _ in }
    }

    @concurrent
    private static func suffix(of file: URL) async -> String? { AudioFile.suffix(of: file) }

    private func handle(_ error: DownloadError, _ song: SongDownload, _ record: Download) async {
        switch error {
        case .networkNotAllowed(let isLowData): hold(isLowData ? .lowDataMode : .needsWiFi)
        case .notWritten(let isDiskFull): hold(isDiskFull ? .noSpace : .noStorage)
        case .request(.server(status: 403, _, _)):
            guard await askPermission(), isWanted(song, record) else { return }
            // Somebody may have changed that just now. If not, it is about this song.
            song.strikes += 1
            if song.strikes > 1 { fail(song, .refused) } else { hold(.noAnswer, isAway: false) }
        case .request(let error):
            switch error {
            case .unreachable, .invalidAnswer, .server(status: 429, _, _), .server(status: 500..., _, _):
                song.strikes += 1
            default: break
            }
            switch refusal(error) {
            case .notFound: await explain(song, record)
            case .refused: fail(song, .refused)
            case .later, .busy: break
            }
        }
    }

    /// The server answers the same for a song that is gone and for one whose file is.
    private func explain(_ song: SongDownload, _ record: Download) async {
        do throws(Refusal) {
            _ = try await ask(.track(song.id))
            if isWanted(song, record) { fail(song, .missing) }
        } catch {
            guard isWanted(song, record) else { return }
            switch error {
            case .notFound: fail(song, .gone)
            case .refused: fail(song, .refused)
            case .later, .busy: break
            }
        }
    }

    private func fail(_ song: SongDownload, _ failure: DownloadFailure) {
        update(song) {
            if restore($0) {
                // There still is the one from before.
            } else if failure != .missing {
                // Nothing goes on from what is there.
                $0.record = $0.record.startedOver(keepsFile: false)
            }
            $0.failure = failure
        }
        save([song.record])
    }

    /// Goes back to the file from before, when there is one.
    func restore(_ song: SongDownload) -> Bool {
        guard let store, let old = song.record.restored(byteCount: store.previousByteCount(of: song.record))
        else { return false }
        song.record = old
        return true
    }

    // MARK: A file that does not play

    /// Gets a file once more that the player could not use, under another name.
    func replace(_ file: URL, of track: Track.ID) {
        guard let store, let song = songs[track], song.record.state == .finished, store.file(of: song.record) == file
        else { return }
        let isWhole = store.byteCount(of: song.record) == song.record.byteCount && song.record.byteCount > 0
        if replaced.insert(track).inserted {
            // Whatever was wrong may be over when the app starts again, so a file that looks right stays until then.
            update(song) { $0.record = $0.record.startedOver(keepsFile: isWhole) }
            save([song.record])
        } else {
            fail(song, .unplayable)
        }
        withoutDetails.removeAll { $0 === song }
        rebuildQueue()
        goOn()
    }
}
