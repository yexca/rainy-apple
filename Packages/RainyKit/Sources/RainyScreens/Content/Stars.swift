import Observation
import RainyAPI
import RainyModel

/// What the listener starred here.
///
/// The server does not announce a star, and the same song is on several screens. So this keeps the latest known state
/// of everything that was changed here, and every screen asks it before it trusts its own copy. What the server was not
/// told yet goes before all of that.
@MainActor @Observable
public final class Stars {
    struct Key: Hashable {
        let type: String
        let id: String

        init(type: String, id: String) {
            self.type = type
            self.id = id
        }

        init<Item: Starrable>(_ item: Item) { self.init(type: Item.annotationType, id: item.starID) }
    }

    /// Goes up whenever the server took a change: a list of starred items is out of date.
    public private(set) var version = 0

    /// What the listener wants and the server does not know; nil when they agree.
    @ObservationIgnored var unsent: (Key) -> Bool? = { _ in nil }
    /// What the server has.
    private var known: [Key: Bool] = [:]
    /// Counts changes that are done, so that an answer that is older than one of them is recognized.
    @ObservationIgnored private var changes = 0
    @ObservationIgnored private var changed: [Key: Int] = [:]

    public init() {}

    public func isStarred(_ item: some Starrable) -> Bool {
        let key = Key(item)
        return unsent(key) ?? known[key] ?? item.isStarred
    }

    /// The server took a change.
    func note(_ isStarred: Bool, for key: Key) {
        known[key] = isStarred
        changes += 1
        changed[key] = changes
        version += 1
    }

    /// Remember this before a request and hand it to `learn(from:asked:)` with the answer.
    var now: Int { changes }

    /// Somebody else may have changed a star since. An answer that was asked for after the last change here is right.
    func learn(from answer: some Any, asked: Int) {
        guard !known.isEmpty, let answer = answer as? any CarriesStars else { return }
        for (key, isStarred) in answer.stars {
            guard let old = known[key], old != isStarred, changed[key, default: 0] <= asked else { continue }
            known[key] = isStarred
        }
    }
}

/// What can be starred.
public protocol Starrable: Annotatable, Identifiable {
    var isStarred: Bool { get }
    var starID: String { get }
}

extension Track: Starrable { public var starID: String { id.rawValue } }
extension Album: Starrable { public var starID: String { id.rawValue } }
extension Artist: Starrable { public var starID: String { id.rawValue } }

/// An answer of the server that tells what is starred.
@MainActor
protocol CarriesStars {
    var stars: [(Stars.Key, Bool)] { get }
}

extension CarriesStars where Self: Starrable {
    var stars: [(Stars.Key, Bool)] { [(Stars.Key(self), isStarred)] }
}

extension Track: CarriesStars {}
extension Album: CarriesStars {}
extension Artist: CarriesStars {}

extension Array: CarriesStars where Element: CarriesStars {
    var stars: [(Stars.Key, Bool)] { flatMap(\.stars) }
}

extension Page: CarriesStars where Item: CarriesStars {
    var stars: [(Stars.Key, Bool)] { items.stars }
}

extension AlbumDetail: CarriesStars {
    var stars: [(Stars.Key, Bool)] { album.stars + tracks.stars }
}

extension ArtistDetail: CarriesStars {
    var stars: [(Stars.Key, Bool)] {
        artist.stars + (albums + appearsOn + groupAlbums + programs).stars + topTracks.stars
            + (members + memberOf).filter(\.hasPage).map(\.artist).stars
    }
}

extension PlaylistDetail: CarriesStars {
    var stars: [(Stars.Key, Bool)] { tracks.stars }
}

extension SearchResult: CarriesStars {
    var stars: [(Stars.Key, Bool)] { artists.stars + albums.stars + tracks.stars }
}

extension Home: CarriesStars {
    var stars: [(Stars.Key, Bool)] { (recentlyAdded + recentlyPlayed + random).stars }
}

extension ProgramShow: CarriesStars {
    var stars: [(Stars.Key, Bool)] { album.stars }
}

extension DailyMix: CarriesStars {
    var stars: [(Stars.Key, Bool)] { tracks.stars }
}

extension WeeklyMix: CarriesStars {
    var stars: [(Stars.Key, Bool)] { tracks.stars }
}

extension ListeningReport: CarriesStars {
    var stars: [(Stars.Key, Bool)] { topTracks.compactMap(\.track).stars }
}

extension Play: CarriesStars {
    var stars: [(Stars.Key, Bool)] { track?.stars ?? [] }
}

extension SongPicks: CarriesStars {
    var stars: [(Stars.Key, Bool)] { (quick + tryNew + onRepeat + rediscover).stars }
}
