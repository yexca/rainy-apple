import Foundation
import RainyModel

enum ReplayGain {
    static func hasTags(_ track: Track) -> Bool { track.rgTrackGain != nil || track.rgAlbumGain != nil }

    /// Linear, 0...1. `measured` is what the server found out about a track without tags.
    static func gain(for track: Track, mode: ReplayGainMode, measured: Loudness?) -> Float {
        let (gain, peak): (Double?, Double?) = switch mode {
        case .off: (nil, nil)
        case _ where !hasTags(track): (measured?.gain, measured?.peak)
        case .track: (track.rgTrackGain ?? track.rgAlbumGain, track.rgTrackPeak ?? track.rgAlbumPeak)
        case .album: (track.rgAlbumGain ?? track.rgTrackGain, track.rgAlbumPeak ?? track.rgTrackPeak)
        }
        guard let gain, gain.isFinite else { return 1 }
        let limit = peak.map { $0 > 0 ? 1 / $0 : 1 } ?? 1
        return Float(min(pow(10, gain / 20), limit, 1))
    }
}

/// Decides which track's loudness to ask the server for: the current and the next one, one at a time.
struct LoudnessLookup {
    enum Step: Equatable { case measure(Track.ID), cancel }

    private(set) var known: [Track.ID: Loudness] = [:]
    /// The track that is being measured.
    private(set) var running: Track.ID?
    /// Uptime until which a busy server is left alone.
    private(set) var busyUntil: TimeInterval?
    /// Not asked for again until another track comes first.
    private var failed: Set<Track.ID> = []
    private var lead: Track.ID?

    /// `wanted` are the tracks without tags, the most important first. While paused nothing new starts.
    mutating func update(wanted: [Track.ID], isPlaying: Bool, now: TimeInterval) -> [Step] {
        var steps: [Step] = []
        var wanted = wanted
        if !isPlaying {
            wanted.removeAll { $0 != running }
        } else if wanted.first != lead {
            lead = wanted.first
            failed = []
        }
        if let running, !wanted.contains(running) {
            self.running = nil
            steps.append(.cancel)
        }
        if wanted.isEmpty || busyUntil.map({ $0.isDue(at: now) }) == true { busyUntil = nil }
        if running == nil, busyUntil == nil,
           let next = wanted.first(where: { known[$0] == nil && !failed.contains($0) }) {
            running = next
            steps.append(.measure(next))
        }
        return steps
    }

    mutating func finish(_ track: Track.ID, with result: Result<Loudness, ServiceError>, now: TimeInterval) {
        guard track == running else { return }
        running = nil
        switch result {
        case .success(let loudness): known[track] = loudness
        case .failure(.busy(let delay)): busyUntil = now + delay.clamped(to: 1...60)
        case .failure(.failed): failed.insert(track)
        }
    }
}

extension TimeInterval {
    /// Whether a deadline has come. A timer may fire a rounding error early.
    func isDue(at now: TimeInterval) -> Bool { self <= now + 0.001 }
}
