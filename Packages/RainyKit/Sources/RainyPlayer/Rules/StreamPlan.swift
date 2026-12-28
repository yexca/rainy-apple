import Foundation
import RainyModel

/// Chooses what to load for an entry.
struct StreamPlan {
    var quality: StreamQuality
    var format: StreamFormat
    /// The downloaded original, if there is one.
    var localFile: URL?
    /// Whether this device decodes the original.
    var isPlayable: Bool

    /// `start` is a file time.
    func source(for track: Track, from start: TimeInterval) -> PlaybackSource {
        let limit = quality.bitrateLimit
        if isPlayable {
            if let localFile { return .file(localFile) }
            guard let limit, track.isLossless || track.bitrate <= 0 || track.bitrate > limit else {
                return .original(track.id)
            }
        }
        return .transcode(track.id, Transcode(format: format, bitrate: limit ?? 320), from: start)
    }
}

extension PlaybackSource {
    var isTranscode: Bool {
        if case .transcode = self { true } else { false }
    }

    var isFile: Bool {
        if case .file = self { true } else { false }
    }
}

extension Track {
    /// The server's own rule (`transcode.IsLossless`).
    public var isLossless: Bool {
        if Self.losslessSuffixes.contains(suffix.lowercased()) { return true }
        let codec = codec.lowercased()
        if Self.losslessCodecs.contains(where: codec.contains) { return true }
        // Some lossy codecs, such as AAC in an m4a, have a bit depth in their tags.
        if Self.lossyCodecs.contains(where: codec.contains) { return false }
        return bitDepth > 0
    }

    private static let losslessSuffixes: Set = [
        "flac", "wav", "aif", "aiff", "ape", "wv", "alac", "dsf", "dff", "tta",
    ]
    private static let losslessCodecs = [
        "flac", "alac", "pcm", "wav", "aiff", "ape", "monkey", "wavpack", "tta", "dsd",
    ]
    private static let lossyCodecs = ["aac", "mp3", "mpeg", "vorbis", "opus", "speex", "musepack", "mpc"]
}
