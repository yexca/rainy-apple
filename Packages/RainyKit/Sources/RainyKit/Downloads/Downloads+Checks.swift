import Foundation
import RainyAPI
import RainyModel
import RainyStore

/// Keeping up with what is on the server. A file is only removed when it is certain that its song was taken out; one
/// that is just not in an answer says nothing.
extension Downloads {
    enum Check: Equatable {
        case permission
        /// Which lists are other ones than last time.
        case playlists
        case collection(DownloadTarget)
        /// Somebody else asked for one.
        case album(AlbumDetail)
        case playlist(PlaylistDetail)
        /// The songs that no list tells about: single ones, and those the server did not have last time.
        case songs
        /// Where the listener is in episodes.
        case positions
    }

    /// Ids are part of the URL, whose length proxies limit.
    static let batch = 100
    /// How many songs a round asks for one by one that the server did not have before. A whole disk may be away.
    private static let missingLimit = 100
    private static let roundInterval: TimeInterval = 15 * 60

    // MARK: When to look

    /// Anything in the library may be different.
    func libraryChanged() {
        wantRound()
        goOn()
    }

    /// Looks at everything, but not again within 15 minutes.
    func wantRound() { isRoundWanted = true }

    /// The server took a star.
    func favoritesChanged() {
        guard targets[.favorites] != nil else { return }
        check(.collection(.favorites))
        goOn()
    }

    /// A screen got an answer. When it is about something that is here, it saves asking for it.
    func notice(_ answer: some Sendable) {
        guard has(answer) else { return }
        switch answer {
        case let detail as AlbumDetail: check(.album(detail), isUrgent: true)
        case let detail as PlaylistDetail: check(.playlist(detail), isUrgent: true)
        default: return
        }
        goOn()
    }

    /// Whether an answer is the page of something that is here.
    func has(_ answer: some Sendable) -> Bool {
        switch answer {
        case let detail as AlbumDetail: targets[.album(detail.album.id)] != nil
        case let detail as PlaylistDetail: targets[.playlist(detail.playlist.id)] != nil
        default: false
        }
    }

    func check(_ check: Check, isUrgent: Bool = false) {
        // The one that is being worked on may have asked already.
        checks.removeAll { $0 == check }
        if isUrgent { checks.insert(check, at: 0) } else { checks.append(check) }
    }

    func startChecks() {
        beginRound()
        guard checkWork == nil, !checks.isEmpty, pause != .notAllowed || checks.contains(.permission) else { return }
        checkWork = Task { [weak self] in await self?.workOnChecks() }
    }

    private func beginRound() {
        guard isRoundWanted else { return }
        let passed = roundBegan.map { now().timeIntervalSince($0) } ?? .infinity
        guard passed < 0 || passed >= Self.roundInterval else {
            guard roundAlarm == nil else { return }
            roundAlarm = Task { [weak self, sleep] in
                guard (try? await sleep(.seconds(Self.roundInterval - passed))) != nil, !Task.isCancelled
                else { return }
                self?.roundAlarm = nil
                self?.goOn()
            }
            return
        }
        isRoundWanted = false
        roundBegan = now()
        roundAlarm?.cancel()
        roundAlarm = nil
        busyChecks = []
        wantLeftOutDetails()
        check(.permission)
        guard !collections.isEmpty else { return }
        check(.playlists)
        for collection in collections {
            switch collection.target {
            case .album, .favorites: check(.collection(collection.target))
            // Those have their own way.
            case .playlist, .song: break
            }
        }
        check(.songs)
        check(.positions)
    }

    private func workOnChecks() async {
        defer { checkWork = nil }
        while !isClosed, pause != .signedOut {
            guard let next = pause == .notAllowed ? checks.first(where: { $0 == .permission }) : checks.first
            else { return }
            checks.removeAll { $0 == next }
            do throws(Refusal) {
                try await perform(next)
            } catch {
                // Otherwise the server does not want to tell. The next round asks again.
                if error.isOpen { return putBack(next, isBusy: error == .busy) }
            }
            beginRound()
        }
    }

    /// It is still to be done, unless somebody asked for it again.
    private func putBack(_ check: Check, isBusy: Bool) {
        guard !checks.contains(check) else { return }
        // Without the permission, nothing goes on.
        guard isBusy, check != .permission else { return checks.insert(check, at: 0) }
        busyChecks.append(check)
        // The others go first, and at the limit it is left out.
        if isFirstLook(check) || busyChecks.count(where: { $0 == check }) < Self.busyLimit { checks.append(check) }
    }

    /// Nobody knows yet which songs to download.
    private func isFirstLook(_ check: Check) -> Bool {
        guard case .collection(let target) = check, let collection = targets[target] else { return false }
        return collection.record.checkedAt == nil
    }

    private func perform(_ check: Check) async throws(Refusal) {
        switch check {
        case .permission: try await learnPermission()
        case .playlists: try await findChangedPlaylists()
        case .collection(let target):
            if let collection = targets[target], !collection.record.isStopped { try await look(at: collection) }
        case .album(let detail): try await settle(detail)
        case .playlist(let detail): try await settle(detail)
        case .songs: try await lookForSongs()
        case .positions:
            let episodes = order.filter { $0.record.state == .finished && $0.track.program }
            try await learnPositions(in: episodes.map(\.id))
        }
    }

    // MARK: May the account download?

    /// Asks once. Without an answer, everything waits as usual.
    /// - Returns: Whether the server just said that it may.
    func askPermission() async -> Bool { (try? await learnPermission()) != nil && mayDownload == true }

    private func learnPermission() async throws(Refusal) {
        let (status, data) = try await ask(.status)
        // Without a user, the server says no to everybody.
        guard status.user != nil else { return }
        let before = mayDownload
        if before != status.mayDownload { mayDownload = status.mayDownload }
        write { try await $0.saveSnapshot(data, of: Endpoint.status.key, isPinned: true) }
        if !status.mayDownload {
            hold(.notAllowed)
        } else if before != true || pause == .notAllowed {
            if pause == .notAllowed { pause = isWaiting ? .noAnswer : nil }
            goOn()
        }
    }

    // MARK: Collections

    private func findChangedPlaylists() async throws(Refusal) {
        let playlists = collections.filter {
            if case .playlist = $0.target { !$0.record.isStopped } else { false }
        }
        guard !playlists.isEmpty else { return }
        let current = Dictionary(try await ask(.playlists).answer.map { ($0.id, $0) }) { first, _ in first }
        for collection in playlists {
            // Songs that come back change the number and not the time.
            if collection.record.checkedAt != nil, !collection.record.isGone, let old = collection.record.playlist,
               let new = current[old.id], let date = new.updatedAt, date == old.updatedAt,
               new.songCount == old.songCount { continue }
            check(.collection(collection.target))
        }
    }

    private func look(at collection: CollectionDownload) async throws(Refusal) {
        do {
            switch collection.target {
            case .album(let id): try await settle(askForPage(.album(id), of: collection))
            case .playlist(let id): try await settle(askForPage(.playlist(id), of: collection))
            case .favorites: try await settleFavorites(collection)
            case .song: check(.songs)
            }
        } catch .notFound {
            guard isCurrent(collection) else { return }
            if case .album(let id) = collection.target, !collection.songs.isEmpty {
                try await follow(collection, from: id)
            } else {
                markAsGone(collection)
            }
        }
    }

    /// Keeps the answer, too. The page of what is downloaded opens without the server.
    private func askForPage<Response>(
        _ endpoint: Endpoint<Response>, of collection: CollectionDownload
    ) async throws(Refusal) -> Response {
        let (answer, data) = try await ask(endpoint)
        if isCurrent(collection) { save(data, of: endpoint) }
        return answer
    }

    private func isCurrent(_ collection: CollectionDownload) -> Bool {
        targets[collection.target] === collection && !collection.record.isStopped && !isClosed
    }

    private func markAsGone(_ collection: CollectionDownload) {
        collection.record.isGone = true
        collection.record.checkedAt = now()
        save(collection)
    }

    private func settle(_ detail: AlbumDetail) async throws(Refusal) {
        let id = detail.album.id
        guard let collection = targets[.album(id)], isCurrent(collection) else { return }
        let absent = try await look(for: Self.absent(from: detail.tracks, in: collection))
        let out = absent.filter { $0.albumId != nil && $0.albumId != id }
        if isCurrent(collection) {
            var edit = DownloadEdit()
            for (album, songs) in Dictionary(grouping: out, by: \.albumId) { hand(songs, to: album, &edit) }
            if !edit.members.isEmpty { write { [edit] in try await $0.apply(edit) } }
        }
        settle(collection, detail.tracks, without: Set(out.map(\.id)), alsoFound: absent) { $0.album = detail.album }
    }

    private func settle(_ detail: PlaylistDetail) async throws(Refusal) {
        let id = detail.playlist.id
        guard let collection = targets[.playlist(id)], isCurrent(collection) else { return }
        let absent = try await look(for: Self.absent(from: detail.tracks, in: collection))
        var (detail, out) = (detail, Set(absent.map(\.id)))
        if !out.isEmpty {
            // Their files may have been missing just a moment ago. They are there now, so the list has to have them.
            detail = try await askForPage(.playlist(id), of: collection)
            out.subtract(detail.tracks.map(\.id))
        }
        settle(collection, detail.tracks, without: out, alsoFound: absent) { $0.playlist = detail.playlist }
    }

    /// The songs with a star, with what the listener changed here and the server did not know when it answered.
    private func settleFavorites(_ collection: CollectionDownload) async throws(Refusal) {
        let asked = outbox.answers
        var tracks = try await askForPage(.starred, of: collection).tracks
        var changes = outbox.stars(ofType: Track.annotationType, since: asked)
        let known = Set(tracks.map(\.id.rawValue))
        let added = changes.filter { $0.value && !known.contains($0.key) }.map { Track.ID($0.key) }
        for some in Self.batches(added) { tracks = try await ask(.tracks(ids: some)).answer.items + tracks }
        changes = outbox.stars(ofType: Track.annotationType, since: asked)
        tracks.removeAll { changes[$0.id.rawValue] == false }
        // Nothing is lost with those. The others may be the last copy, and the server is asked first.
        let removed = Set(collection.songs.filter { changes[$0.rawValue] == false && file(of: $0) == nil })
        let absent = try await look(for: Self.absent(from: tracks, in: collection).filter { !removed.contains($0) })
        let out = absent.filter { !(changes[$0.id.rawValue] ?? ($0.starredAt != nil)) }
        settle(collection, tracks, without: removed.union(out.map(\.id)), alsoFound: absent) { _ in }
    }

    private static func absent(from tracks: [Track], in collection: CollectionDownload) -> [Track.ID] {
        let present = Set(tracks.map(\.id))
        var seen: Set<Track.ID> = []
        return collection.songs.filter { !present.contains($0) && seen.insert($0).inserted }
    }

    private static func batches(_ ids: [Track.ID]) -> [[Track.ID]] {
        stride(from: 0, to: ids.count, by: batch).map { Array(ids[$0..<min($0 + batch, ids.count)]) }
    }

    /// Finds out about songs that are not in an answer, and marks those that the server does not have.
    /// - Parameter asksAgain: Whether to ask one by one about those whose file was missing last time, too.
    /// - Returns: Those that it does have.
    private func look(for ids: [Track.ID], asksAgain: Bool = false) async throws(Refusal) -> [Track] {
        var found: [Track] = []
        for some in Self.batches(ids) { found += try await ask(.tracks(ids: some)).answer.items }
        let present = Set(found.map(\.id))
        let absent = ids.filter { !present.contains($0) && songs[$0]?.failure != .gone }
        let known = absent.filter { songs[$0]?.failure == .missing }
        // Other ones each time, so that all of them have their turn.
        let again = asksAgain ? Set(known.shuffled().prefix(Self.missingLimit)) : []
        let skipped = Set(known).subtracting(again)
        var failures: [Track.ID: DownloadFailure] = [:]
        // Also when the server goes away in the middle.
        defer { mark(failures) }
        for id in absent where !skipped.contains(id) {
            do {
                let track = try await ask(.track(id)).answer
                // One that is there after all came back just now, and nobody knows what that means for a list.
                if track.missing { failures[id] = .missing }
            } catch .notFound {
                failures[id] = .gone
            } catch {
                if error.isOpen { throw error }
                // It stays as it is.
            }
        }
        return found
    }

    /// The server does not have some songs, or not their files. What is here stays.
    private func mark(_ failures: [Track.ID: DownloadFailure]) {
        let changed = order.filter { song in
            // A transfer finds out by itself.
            guard let failure = failures[song.id], song.transfer == nil else { return false }
            return song.failure != .removed && song.failure != failure
        }
        guard !changed.isEmpty else { return }
        update(changed) {
            // While a newer file waits, the one from before is the only copy.
            _ = restore($0)
            $0.failure = failures[$0.id]
        }
        save(changed.map(\.record))
        rebuildQueue()
    }

    /// Gives a collection the songs that the server told.
    /// - Parameters:
    ///   - out: Songs that were taken out for certain. All others stay, whether the server told about them or not.
    ///   - found: Songs that are not in the list, and what the server told about them.
    private func settle(
        _ collection: CollectionDownload, _ tracks: [Track], without out: Set<Track.ID>, alsoFound found: [Track],
        _ describe: (inout SavedCollection) -> Void
    ) {
        guard isCurrent(collection) else { return }
        var edit = DownloadEdit()
        let old = Set(collection.songs)
        let members = Self.merge(tracks.map(\.id), into: collection.songs, without: out)
        if members != collection.songs { edit.members = [collection.record.collection: members] }
        let unclaimed = setSongs(members, of: collection)

        describe(&collection.record)
        collection.record.checkedAt = now()
        collection.record.isGone = false
        edit.collections = [collection.record]
        if let cover = collection.coverArt, !missingCovers.contains(cover) { missingCovers.append(cover) }

        remove(unclaimed, &edit)
        learn(tracks + found, &edit)
        // The listener removed a song from something else, and wants it as a part of this.
        for id in members where !old.contains(id) {
            guard let song = songs[id], song.failure == .removed else { continue }
            update(song) { $0.failure = nil }
            edit.downloads.append(song.record)
        }
        var new: [Download] = []
        var seen: Set<Track.ID> = []
        for track in tracks where songs[track.id] == nil && seen.insert(track.id).inserted {
            new.append(newDownload(track))
        }
        add(new)
        edit.downloads += new
        write { [edit] in try await $0.apply(edit) }
        if !unclaimed.isEmpty { removeUnusedCovers() }
        rebuildQueue()
        goOn()
    }

    /// The new order, with the old songs that are not in it behind the ones they followed.
    static func merge(_ new: [Track.ID], into old: [Track.ID], without out: Set<Track.ID>) -> [Track.ID] {
        let present = Set(new)
        var first: [Track.ID] = []
        var followers: [Track.ID: [Track.ID]] = [:]
        var last: Track.ID?
        for id in old {
            if present.contains(id) {
                last = id
            } else if !out.contains(id) {
                if let last { followers[last, default: []].append(id) } else { first.append(id) }
            }
        }
        return first + new.flatMap { [$0] + (followers.removeValue(forKey: $0) ?? []) }
    }

    /// The details of songs as the server has them now.
    private func learn(_ tracks: [Track], _ edit: inout DownloadEdit) {
        var changed: Set<Track.ID> = []
        var undescribed: [SongDownload] = []
        for track in tracks {
            guard let song = songs[track.id] else { continue }
            var record = song.record
            var isOther = track.soundsDifferent(from: record.track)
            let isDescribed = track.isDescribed(like: record.track)
            record.track = track
            if !isDescribed { record.hasDetails = false }
            switch song.failure {
            case .missing, .gone:
                record.failure = nil
                // Its details are already those of the file that was away.
                if record.isRestored { isOther = true }
            case .unsupported: if canPlay(track) { record.failure = nil }
            case .unrecognized, .unplayable, .refused: if isOther { record.failure = nil }
            case .removed, nil: break
            }
            if isOther, canPlay(track), record.state == .finished {
                record = record.startedOver(keepsFile: true)
            } else if record.state == .waiting, song.transfer == nil, !canPlay(track) {
                record.failure = DownloadFailure.unsupported.rawValue
            }
            guard record != song.record else { continue }
            update(song) { $0.record = record }
            edit.downloads.append(record)
            changed.insert(track.id)
            if record.state == .finished, !record.hasDetails { undescribed.append(song) }
        }
        withoutDetails.removeAll { changed.contains($0.id) }
        withoutDetails += undescribed
    }

    // MARK: An album that has another id

    /// The id of an album is made from its name. When it is gone, its songs tell where they are now.
    private func follow(_ collection: CollectionDownload, from old: Album.ID) async throws(Refusal) {
        let ids = Self.absent(from: [], in: collection)
        let found = try await look(for: ids)
        guard isCurrent(collection) else { return }
        let albums = Dictionary(grouping: found.filter { $0.albumId != nil && $0.albumId != old }) { $0.albumId }
        let largest = albums.max {
            ($0.value.count, $1.key?.rawValue ?? "") < ($1.value.count, $0.key?.rawValue ?? "")
        }
        var edit = DownloadEdit()
        guard let new = largest?.key else {
            // As long as one of them may come back, the album may, too.
            guard found.isEmpty, !ids.contains(where: { songs[$0]?.failure == .missing }) else {
                return markAsGone(collection)
            }
            keepAsSingles(ids, &edit)
            return replace(collection, &edit)
        }
        // Songs that went somewhere else are not lost just because the album was taken apart.
        let elsewhere = Set(found.filter { $0.albumId != nil && $0.albumId != new }.map(\.id))
        let rest = ids.filter { !elsewhere.contains($0) }
        keepAsSingles(ids.filter(elsewhere.contains), &edit)
        if targets[.album(new)] == nil {
            var record = SavedCollection(DownloadTarget.album(new).collection)
            record.album = collection.album
            record.album?.id = new
            record.members = rest
            add(record)
            edit.collections.append(record)
            edit.members[record.collection] = rest
        } else {
            let present = Set(found.map(\.id))
            hand(found.filter { !elsewhere.contains($0.id) }, to: new, &edit)
            keepAsSingles(rest.filter { !present.contains($0) }, &edit)
        }
        check(.collection(.album(new)), isUrgent: true)
        replace(collection, &edit)
    }

    /// Gives songs to the album that the server has them in now, when that one is here, too. Otherwise their files would
    /// go before that album is looked at.
    private func hand(_ tracks: [Track], to album: Album.ID?, _ edit: inout DownloadEdit) {
        guard let album, let collection = targets[.album(album)] else { return }
        let own = Set(collection.songs)
        let members = collection.songs + tracks.map(\.id).filter { !own.contains($0) }
        guard members != collection.songs else { return }
        _ = setSongs(members, of: collection)
        edit.members[collection.record.collection] = members
    }

    /// Lets go of a collection whose songs have other ones now.
    private func replace(_ collection: CollectionDownload, _ edit: inout DownloadEdit) {
        let unclaimed = setSongs([], of: collection)
        remove(collection)
        edit.removedCollections = [collection.record.collection]
        remove(unclaimed, &edit)
        write { [edit] in try await $0.apply(edit) }
        removeUnusedCovers()
        rebuildQueue()
        goOn()
    }

    /// A song without a file that the server does not have is of no use.
    private func keepAsSingles(_ ids: [Track.ID], _ edit: inout DownloadEdit) {
        for id in ids {
            guard let song = songs[id], song.failure != .removed, file(of: id) != nil || song.failure != .gone,
                  targets[.song(id)] == nil else { continue }
            var record = SavedCollection(DownloadTarget.song(id).collection)
            record.members = [id]
            record.checkedAt = now()
            add(record)
            edit.collections.append(record)
            edit.members[record.collection] = [id]
        }
    }

    // MARK: Songs

    private func lookForSongs() async throws(Refusal) {
        let ids = order.filter { song in
            song.failure == .missing || song.failure == .gone
                || targets[.song(song.id)]?.record.isStopped == false
        }.map(\.id)
        guard !ids.isEmpty else { return }
        let found = try await look(for: ids, asksAgain: true)
        var edit = DownloadEdit()
        learn(found, &edit)
        guard !edit.downloads.isEmpty else { return }
        write { [edit] in try await $0.apply(edit) }
        rebuildQueue()
        goOn()
    }
}
