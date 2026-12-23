import RainyAPI
import RainyModel
import RainyPlayer

extension Account {
    /// The lyrics of what plays; an empty sheet when there are none.
    public func lyrics(of entry: QueueEntry) async throws(APIError) -> LyricSheet {
        guard let track = entry.track else { return .none }
        do {
            return LyricSheet(try await send(.lyrics(of: track.id)), segment: entry.segment)
        } catch .server(status: 404, _, _) {
            return .none
        }
    }
}
