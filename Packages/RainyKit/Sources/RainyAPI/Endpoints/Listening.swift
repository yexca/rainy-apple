import Foundation
import RainyModel

extension Endpoint where Response == ListeningReport {
    /// - Parameters:
    ///   - from: Nil for the first play.
    ///   - to: Nil for now; not included.
    ///   - timeZone: Where days and hours begin.
    ///   - limit: Length of each top list; at most 50.
    public static func listeningReport(
        from: Date? = nil,
        to: Date? = nil,
        timeZone: TimeZone = .current,
        limit: Int = 10
    ) -> Self {
        Self("listening", "report", query: [
            "from": from.map { String($0.millisecondsSince1970) },
            "to": to.map { String($0.millisecondsSince1970) },
            "tz": timeZone.identifier,
            "limit": String(limit),
        ])
    }
}

extension Endpoint where Response == Page<Play> {
    /// Newest first. `to` is not included; `limit` is at most 500.
    public static func listeningHistory(
        from: Date? = nil,
        to: Date? = nil,
        offset: Int = 0,
        limit: Int = 50
    ) -> Self {
        Self("listening", "history", query: [
            "from": from.map { String($0.millisecondsSince1970) },
            "to": to.map { String($0.millisecondsSince1970) },
            "offset": String(offset),
            "limit": String(limit),
        ])
    }
}

extension Endpoint where Response == [Track] {
    /// The songs played last, each once. At most 500.
    public static func recentTracks(limit: Int = 50) -> Self {
        Self("recent-tracks", query: ["limit": String(limit)])
    }
}

// MARK: - Recommendations

extension Endpoint where Response == [Track] {
    /// Songs to follow `seeds`, newest last. At most 10 seeds, 1,000 exclusions, and 50 songs.
    public static func mix(seeds: [Track.ID], excluding: [Track.ID] = [], limit: Int = 10) -> Self {
        Self("recommend", "mix", method: .post, body: Mix(seeds: seeds, exclude: excluding, limit: limit))
    }
}

extension Endpoint where Response == DailyMix {
    public static func dailyMix(timeZone: TimeZone = .current) -> Self {
        Self("recommend", "daily", query: ["tz": timeZone.identifier])
    }
}

extension Endpoint where Response == WeeklyMix {
    public static func weeklyMix(timeZone: TimeZone = .current) -> Self {
        Self("recommend", "weekly", query: ["tz": timeZone.identifier])
    }
}

extension Endpoint where Response == SongPicks {
    /// Every request picks other songs.
    public static var songPicks: Self { Self("recommend", "picks") }
}

private struct Mix: Encodable {
    let seeds: [Track.ID]
    let exclude: [Track.ID]
    let limit: Int
}
