import Foundation
import RainyModel

/// None of these URLs carries the session.
extension APIClient {
    /// The track's own file, with byte ranges.
    public func streamURL(for track: Track.ID) -> URL {
        credential.address.url(["stream", track.rawValue], query: ["format": "raw"])
    }

    /// A live transcode that starts at `start` seconds. It has no byte ranges and no length.
    /// - Parameter bitrate: In kbit/s.
    public func streamURL(
        for track: Track.ID,
        as format: StreamFormat,
        bitrate: Int,
        from start: TimeInterval = 0
    ) -> URL {
        credential.address.url(["stream", track.rawValue], query: [
            "format": format.rawValue,
            "bitrate": String(bitrate),
            "offset": start > 0 ? String((start * 1000).rounded() / 1000) : nil,
        ])
    }

    /// The session for a system player, which cannot send the header that API requests use. Printing a cookie shows
    /// the token.
    public var playbackCookies: [HTTPCookie] {
        guard let token = credential.token else { return [] }
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: sessionCookieName,
            .value: token.value,
            .path: "/",
            .originURL: credential.address.url,
        ]
        if credential.address.isEncrypted { properties[.secure] = "TRUE" }
        return HTTPCookie(properties: properties).map { [$0] } ?? []
    }

    /// A picture at least `size` pixels wide where the original is, up to 2,048.
    public func coverURL(_ coverArt: String, size: Int) -> URL {
        // The server rounds up to these sizes. Doing it here gives equal pictures one URL.
        let size = [64, 128, 256, 512, 1024].first { $0 >= size } ?? 2048
        return credential.address.url(["cover", coverArt], query: ["size": String(size)])
    }

    /// The data of a picture that was loaded before in the same size.
    public func cachedCover(_ coverArt: String, size: Int) -> Data? {
        coverCache?.cachedResponse(for: cacheKey(coverArt, size))?.data
    }

    /// The cache writes requests to disk, so it only ever sees one without the session.
    private func cacheKey(_ coverArt: String, _ size: Int) -> URLRequest {
        URLRequest(url: coverURL(coverArt, size: size))
    }

    /// The data of a picture, from the cache if it is there.
    public func cover(_ coverArt: String, size: Int) async throws(APIError) -> Data {
        if let picture = cachedCover(coverArt, size: size) { return picture }
        let key = cacheKey(coverArt, size)
        do {
            var request = key
            request.authorize(with: credential.token)
            let (data, response) = try await HTTP.answer(to: request)
            guard response.mimeType?.hasPrefix("image/") == true else { throw APIError.invalidAnswer }
            // The server marks a picture whose id changes with it.
            if response.value(forHTTPHeaderField: "Cache-Control")?.contains("immutable") == true {
                coverCache?.storeCachedResponse(CachedURLResponse(response: response, data: data), for: key)
            }
            return data
        } catch {
            throw APIError(error)
        }
    }
}
