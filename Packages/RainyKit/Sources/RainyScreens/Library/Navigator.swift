import Observation
import RainyModel

/// Where the listener is. Every place keeps the pages opened on top of it.
@MainActor @Observable
public final class Navigator {
    public var place = Place.home
    /// The search page should put the cursor into its field, and then sets this back.
    public var wantsToType = false
    private var paths: [Place: [Destination]] = [:]

    public init() {}

    public subscript(path place: Place) -> [Destination] {
        get { paths[place, default: []] }
        set { paths[place] = newValue }
    }

    /// Opens a page where the listener is, unless it is the one in front.
    public func open(_ destination: Destination) {
        if self[path: place].last != destination { self[path: place].append(destination) }
    }

    /// Opens the search page itself, ready to type.
    public func search() {
        show([], in: .search)
        wantsToType = true
    }

    /// The window became narrow or wide, which have different places. The listener stays on the same page.
    public func adapt(toNarrow isNarrow: Bool) {
        switch place {
        case .section(let section) where isNarrow:
            show([.section(section)] + self[path: place], in: .library)
        case .playlist(let playlist) where isNarrow:
            show([.playlist(playlist)] + self[path: place], in: .playlists)
        case .library where !isNarrow:
            if case .section(let section)? = self[path: .library].first {
                show(Array(self[path: .library].dropFirst()), in: .section(section))
            } else {
                show(self[path: .library], in: .section(.albums))
            }
        default: break
        }
    }

    /// A playlist that is gone has no place any more.
    public func playlistsChanged(to playlists: [Playlist]) {
        if case .playlist(let id) = place, !playlists.contains(where: { $0.id == id }) { place = .playlists }
    }

    private func show(_ path: [Destination], in place: Place) {
        self[path: place] = path
        self.place = place
    }
}
