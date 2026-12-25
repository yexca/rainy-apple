import RainyAPI
import RainyModel
import RainyPlayer

extension Account {
    /// The lyrics of what plays; an empty sheet when there are none.
    func lyrics(of entry: QueueEntry) async throws(APIError) -> LyricSheet {
        guard let track = entry.track else { return .none }
        do {
            let request = Endpoint.lyrics(of: track.id)
            return LyricSheet(try await send(request, keptAs: request), segment: entry.segment)
        } catch .server(status: 404, _, _) {
            return .none
        }
    }

    /// The ones from last time, or those that were downloaded with the song.
    func lastLyrics(of entry: QueueEntry) async -> LyricSheet? {
        guard let track = entry.track, let lyrics = await session.lastAnswer(to: .lyrics(of: track.id)) else {
            return nil
        }
        return LyricSheet(lyrics, segment: entry.segment)
    }
}
