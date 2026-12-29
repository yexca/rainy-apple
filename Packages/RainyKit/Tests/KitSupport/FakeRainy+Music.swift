import Foundation
import LoopbackServer
@testable import RainyModel

/// Songs, their files, and what goes with them.
extension FakeRainy {
    struct Music {
        var mayDownload = true
        /// Originals that are not `FakeRainy.file(of:)`.
        var files: [Track.ID: Data] = [:]
        /// Changes the `ETag` of a file.
        var versions: [Track.ID: Int] = [:]
        /// After how many bytes the next downloads of a track break off, one after the other.
        var cuts: [Track.ID: [Int]] = [:]
        var lyrics: [Track.ID: String] = [:]
        var segments: [Track.ID: [TrackSegment]] = [:]
        var pictures: [String: Data] = [:]
        var loudness: [Track.ID: Loudness] = [:]
    }

    /// How long the file of every track is.
    static let fileSize: Int64 = 32_044

    /// Two seconds that are nearly silent, and different for every track. 8,000 samples a second, 16 bits, one channel.
    static func file(of track: Track.ID) -> Data {
        let size = Int(fileSize) - 44
        func bytes(_ numbers: UInt32...) -> Data {
            numbers.reduce(into: Data()) { $0 += withUnsafeBytes(of: $1.littleEndian, Array.init) }
        }
        let samples = Data(track.rawValue.utf8.flatMap { [$0, 0] as [UInt8] } + [0, 0])
        var sound = samples
        while sound.count < size { sound += sound }
        return Data("RIFF".utf8) + bytes(UInt32(36 + size)) + Data("WAVEfmt ".utf8)
            + bytes(16, 1 | 1 << 16, 8000, 16_000, 2 | 16 << 16)
            + Data("data".utf8) + bytes(UInt32(size)) + sound.prefix(size)
    }

    /// An album with songs of this server.
    static func album(_ id: Album.ID, _ ids: [Track.ID], _ change: (inout Track) -> Void = { _ in }) -> SharedAlbum {
        var album = Album(id: id)
        album.name = "Album \(id)"
        let tracks = ids.map { trackId in
            var track = Track(id: trackId)
            (track.title, track.albumId, track.suffix, track.duration) = ("Song \(trackId)", id, "wav", 2)
            (track.codec, track.size) = ("wav/pcm", fileSize)
            change(&track)
            return track
        }
        return SharedAlbum(album: album, tracks: tracks)
    }

    /// Holds back answers after the first bytes of the files, until somebody finishes what is returned.
    func hold(_ ids: Set<Track.ID>) -> AsyncStream<Never>.Continuation {
        let (gate, open) = AsyncStream<Never>.makeStream()
        change {
            $0.intercept = { request, reply in
                let id = Track.ID(String(request.path.split(separator: "/").last ?? ""))
                guard request.path.hasPrefix("/api/download/"), ids.contains(id), request.headers["range"] == nil
                else { return false }
                let file = Self.file(of: id)
                let headers = ["Content-Disposition": "attachment", "ETag": "\"\(file.count)-1\""]
                try await reply.begin(headers: headers, length: file.count)
                try await reply.write(file.prefix(10_000))
                for await _ in gate {}
                try await reply.write(file.dropFirst(10_000))
                return true
            }
        }
        return open
    }

    static func answerAboutMusic(
        _ request: LoopbackServer.Request, _ path: [String], _ reply: LoopbackServer.Reply, _ state: Store
    ) async throws {
        let now = state.now.withLock { $0 }
        let track = path.count > 1 ? Track.ID(path[1]) : ""
        switch (path[0], path.count, path.last) {
        case ("auth", 2, "status"):
            let user = #"{"id":"u1","username":"listener"}"#
            let status = #"{"initialized":true,"user":\#(user),"mayDownload":\#(now.music.mayDownload)}"#
            try await reply.send(json: status)
        case ("tracks", 1, _):
            let ids = (request.query["ids"] ?? "").split(separator: ",").map { Track.ID(String($0)) }
            try await reply.send(json: page(now.tracks(ids), for: request))
        case ("starred", 1, _):
            let starred = now.allTracks.map(\.id).filter { now.stars.contains("track/\($0.rawValue)") }
            try await reply.send(json: #"{"artists":[],"albums":[],"tracks":\#(json(now.tracks(starred)))}"#)
        case ("tracks", 2, _):
            guard let track = now.track(track) else { return try await notFound(reply) }
            try await reply.send(json: json(track))
        case ("tracks", 3, "segments"):
            guard now.track(track) != nil else { return try await notFound(reply) }
            try await reply.send(json: json(now.music.segments[track] ?? []))
        case ("lyrics", 2, _):
            guard let lyrics = now.music.lyrics[track] else { return try await notFound(reply) }
            try await reply.send(json: json(Lyrics(raw: lyrics)))
        case ("loudness", 2, _):
            guard let loudness = now.music.loudness[track] else {
                return try await reply.send(503, headers: ["Retry-After": "30"])
            }
            try await reply.send(json: json(loudness))
        case ("cover", 2, _):
            guard let picture = now.music.pictures[path[1]] else { return try await notFound(reply) }
            try await reply.send(headers: ["Content-Type": "image/jpeg"], body: picture)
        case ("download", 2, _):
            guard now.music.mayDownload else {
                return try await reply.send(403, json: #"{"error":{"code":"forbidden","message":""}}"#)
            }
            guard now.track(track)?.missing == false else { return try await notFound(reply) }
            try await sendFile(of: track, for: request, reply, state)
        default: try await notFound(reply)
        }
    }

    /// As Go's `http.ServeContent`, which Rainy uses.
    private static func sendFile(
        of track: Track.ID, for request: LoopbackServer.Request, _ reply: LoopbackServer.Reply, _ state: Store
    ) async throws {
        let (music, cut) = state.now.withLock { state in
            let cuts = state.music.cuts[track] ?? []
            state.music.cuts[track] = Array(cuts.dropFirst())
            return (state.music, cuts.first)
        }
        let file = music.files[track] ?? file(of: track)
        let etag = "\"\(file.count)-\(music.versions[track, default: 1])\""
        var headers = [
            "Content-Type": "audio/wav", "Content-Disposition": "attachment; filename=song.wav", "ETag": etag,
        ]
        var (status, body) = (200, file[...])
        if let range = request.headers["range"], request.headers["if-range"].map({ $0 == etag }) ?? true {
            guard let part = request.byteRange(of: file.count) else {
                headers = ["Content-Range": "bytes */\(file.count)", "Content-Type": "text/plain"]
                return try await reply.send(416, headers: headers, body: Data("invalid range: \(range)".utf8))
            }
            (status, body) = (206, file[part])
            headers["Content-Range"] = "bytes \(part.lowerBound)-\(part.upperBound - 1)/\(file.count)"
        }
        try await reply.begin(status, headers: headers, length: body.count)
        guard let cut, cut < body.count else { return try await reply.write(Data(body)) }
        try await reply.write(Data(body.prefix(cut)))
        // What was sent has to arrive before the connection breaks, also on a busy machine.
        try await Task.sleep(for: .milliseconds(300))
        reply.cut()
    }
}

extension FakeRainy.State {
    /// Everything the library has. In more than one album, a track is of the first.
    var allTracks: [Track] {
        var known: Set<Track.ID> = []
        return (albums.flatMap(\.tracks) + songs).filter { known.insert($0.id).inserted }
    }

    /// Also one without a file, but none that is gone.
    func track(_ id: Track.ID) -> Track? { allTracks.first { $0.id == id }.flatMap(visible) }

    /// In this order, as in every list: without those that have no file.
    func tracks(_ ids: [Track.ID]) -> [Track] {
        let known = Dictionary(uniqueKeysWithValues: allTracks.map { ($0.id, $0) })
        return ids.compactMap { missing.contains($0) ? nil : known[$0].flatMap(visible) }
    }

    private func visible(_ track: Track) -> Track? {
        guard !gone.contains(track.id.rawValue) else { return nil }
        var track = track
        if missing.contains(track.id) { track.missing = true }
        if stars.contains("track/\(track.id)") { track.starredAt = Date(millisecondsSince1970: 1_700_000_000_000) }
        return track
    }

    /// Moves a track to another album, or takes it out of the library.
    mutating func move(_ id: Track.ID, to album: Album.ID?) {
        guard var track = track(id) else { return }
        track.albumId = album
        for index in albums.indices { albums[index].tracks.removeAll { $0.id == id } }
        songs.removeAll { $0.id == id }
        guard let album else { return }
        if let index = albums.firstIndex(where: { $0.album.id == album }) { albums[index].tracks.append(track) }
    }
}
