import RainyModel

/// The tracks of one disc of an album.
public struct Disc: Identifiable, Equatable, Sendable {
    public let number: Int
    /// "" when the tags name none.
    public let subtitle: String
    public var tracks: [Track]

    public var id: Int { number }

    /// In the order the server sent the tracks.
    public static func discs(of tracks: [Track]) -> [Disc] {
        var discs: [Disc] = []
        for track in tracks {
            // Many files of a single disc have no number.
            let number = max(track.discNumber, 1)
            if let place = discs.firstIndex(where: { $0.number == number }) {
                discs[place].tracks.append(track)
            } else {
                discs.append(Disc(number: number, subtitle: track.discSubtitle, tracks: [track]))
            }
        }
        return discs
    }
}
