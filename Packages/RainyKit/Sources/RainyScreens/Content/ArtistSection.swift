import RainyModel

/// The artists of one letter.
public struct ArtistSection: Identifiable, Equatable, Sendable {
    /// `A`–`Z` or `#`.
    public let letter: String
    public var artists: [Artist]

    public var id: String { letter }

    /// Groups a list that the server sorted by name.
    public static func sections(of artists: [Artist]) -> [ArtistSection] {
        var sections: [ArtistSection] = []
        var places: [String: Int] = [:]
        for artist in artists {
            let letter = artist.indexKey.isEmpty ? "#" : artist.indexKey
            if let place = places[letter] {
                sections[place].artists.append(artist)
            } else {
                places[letter] = sections.count
                sections.append(ArtistSection(letter: letter, artists: [artist]))
            }
        }
        return sections
    }
}
