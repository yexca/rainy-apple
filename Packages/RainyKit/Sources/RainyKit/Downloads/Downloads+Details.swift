import Foundation
import RainyAPI
import RainyModel
import RainyStore

/// What goes with a song, so that everything about it works without the server: lyrics, the songs inside the file, the
/// cover, how loud it is, and where the listener stopped in an episode. A song without them is still downloaded.
extension Downloads {
    /// The answers that are kept for a song.
    static func snapshots(of track: Track.ID) -> [String] {
        [Endpoint.lyrics(of: track).key, Endpoint.segments(of: track).key, Endpoint.loudness(of: track).key]
    }

    func startDetails() {
        guard !isResting else { return }
        if detailWork == nil, !withoutDetails.isEmpty || !missingCovers.isEmpty {
            isFindingDetails = true
            detailWork = Task { [weak self] in await self?.findDetails() }
        }
        if loudnessWork == nil, !unmeasured.isEmpty {
            loudnessWork = Task { [weak self] in await self?.measure() }
        }
    }

    private func findDetails() async {
        defer {
            detailWork = nil
            isFindingDetails = false
        }
        do throws(Refusal) {
            while !isClosed {
                if let song = withoutDetails.first {
                    do {
                        try await findDetails(of: song)
                    } catch .busy {
                        withoutDetails = putBack(song, in: withoutDetails, as: song.id) { $0 === song }
                        throw .busy
                    }
                    withoutDetails.removeAll { $0 === song }
                } else if let cover = missingCovers.first {
                    do {
                        try await keepCover(cover)
                    } catch .busy {
                        missingCovers = putBack(cover, in: missingCovers, as: cover) { $0 == cover }
                        throw .busy
                    }
                    if !missingCovers.contains(cover) { removeUnusedCovers() }
                    missingCovers.removeAll { $0 == cover }
                } else {
                    return
                }
            }
        } catch {
            // The next try goes on with what is first then.
        }
    }

    /// The others go first, and at the limit it is left out.
    private func putBack<Item>(
        _ item: Item, in items: [Item], as key: AnyHashable, _ isSame: (Item) -> Bool
    ) -> [Item] {
        busyDetails.append(key)
        // It may have been removed in the meantime.
        guard items.contains(where: isSame) else { return items }
        let others = items.filter { !isSame($0) }
        return busyDetails.count { $0 == key } < Self.busyLimit ? others + [item] : others
    }

    /// What was left out gets another chance.
    func wantLeftOutDetails() {
        guard !busyDetails.isEmpty else { return }
        busyDetails = []
        let known = Set(withoutDetails.map(\.id))
        withoutDetails += order.filter {
            $0.record.state == .finished && !$0.record.hasDetails && !known.contains($0.id)
        }
        missingCovers += Set(collections.compactMap(\.coverArt)).subtracting(missingCovers)
    }

    private func findDetails(of song: SongDownload) async throws(Refusal) {
        let track = song.track
        try await keep(.lyrics(of: track.id), of: song, if: track.hasLyrics)
        try await keep(.segments(of: track.id), of: song, if: track.segmentCount > 0)
        if isHere(song), !track.coverArt.isEmpty {
            try await keepCover(track.coverArt)
            if !isHere(song) { removeUnusedCovers() }
        }
        if isHere(song), track.program { try await learnPositions(in: [track.id]) }
        guard isHere(song) else { return }
        // It may have changed in the meantime. Then this is done once more.
        if song.track.isDescribed(like: track) { song.record.hasDetails = true }
        save([song.record])
        if levelsLoudness(), !track.hasReplayGain {
            unmeasured.append(track.id)
            startDetails()
        }
    }

    /// The listener may remove the song while the server is asked. Nobody would remove what is kept after that.
    private func isHere(_ song: SongDownload) -> Bool { isCurrent(song) && song.record.state == .finished }

    /// Asks for something and keeps the answer. That there is none is an answer, too.
    private func keep<Response>(
        _ endpoint: Endpoint<Response>, of song: SongDownload, if isThere: Bool
    ) async throws(Refusal) {
        guard isHere(song) else { return }
        guard isThere else {
            var edit = DownloadEdit()
            edit.removedSnapshots = [endpoint.key]
            write { [edit] in try await $0.apply(edit) }
            return
        }
        do {
            let data = try await ask(endpoint).data
            if isHere(song) { save(data, of: endpoint) }
        } catch {
            if error.isOpen { throw error }
            // The server has none.
        }
    }

    func save<Response>(_ answer: Data, of endpoint: Endpoint<Response>) {
        write { [key = endpoint.key] in try await $0.saveSnapshot(answer, of: key, isPinned: true) }
    }

    private func keepCover(_ coverArt: String) async throws(Refusal) {
        guard let store, (try? await store.cover(coverArt)) == nil else { return }
        do throws(APIError) {
            // It may come from the cache, so it does not tell that the server is there.
            let picture = try await client.cover(coverArt, size: CoverSource.size)
            write { try await $0.saveCover(picture, as: coverArt) }
        } catch {
            let refusal = refusal(error)
            if refusal.isOpen { throw refusal }
        }
    }

    /// One after the other, because the server measures only one at a time. When it is busy, the song goes without.
    private func measure() async {
        defer { loudnessWork = nil }
        while !isClosed, let track = unmeasured.first {
            let endpoint = Endpoint.loudness(of: track)
            let measured = try? await client.load(endpoint)
            guard !Task.isCancelled else { return }
            unmeasured.removeAll { $0 == track }
            if let measured {
                answered()
                keep(measured.data, to: endpoint, for: track)
            }
        }
    }

    // MARK: What the player asks for

    /// An answer that was kept for a song that is here.
    func kept<Response>(_ endpoint: Endpoint<Response>, for track: Track.ID) async -> Response? {
        guard file(of: track) != nil, let snapshot = try? await store?.snapshot(of: endpoint.key) else { return nil }
        return endpoint.read(snapshot.content)
    }

    /// Keeps an answer that somebody else got for a song that is here.
    func keep<Response>(_ answer: Data, to endpoint: Endpoint<Response>, for track: Track.ID) {
        guard let song = songs[track], song.failure != .removed else { return }
        save(answer, of: endpoint)
    }

    // MARK: Positions

    /// Asks where the listener is in episodes, for the time without a server.
    func learnPositions(in episodes: [Track.ID]) async throws(Refusal) {
        for start in stride(from: 0, to: episodes.count, by: Self.batch) {
            let some = Array(episodes[start..<min(start + Self.batch, episodes.count)])
            let asked = outbox.answers
            outbox.learn(try await ask(.bookmarks(of: some)).answer, about: some, asked: asked)
        }
    }
}

extension Track {
    /// Whether what goes with the song is likely still the same.
    func isDescribed(like other: Track) -> Bool {
        coverArt == other.coverArt && hasLyrics == other.hasLyrics && segmentCount == other.segmentCount
            && updatedAt == other.updatedAt
    }

    /// Whether the sound of the file is another one, and not only its tags.
    func soundsDifferent(from other: Track) -> Bool {
        codec != other.codec || bitrate != other.bitrate || sampleRate != other.sampleRate
            || bitDepth != other.bitDepth || abs(duration - other.duration) > 0.01
    }
}
