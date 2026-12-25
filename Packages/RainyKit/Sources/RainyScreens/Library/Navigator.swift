import Observation
import RainyModel

/// Where the listener is in one window. Every place keeps the pages opened on top of it.
@MainActor @Observable
public final class Navigator {
    public var place = Place.home {
        didSet { if place == .home, oldValue != .home { homeVisits += 1 } }
    }
    public let home = HomeModel()
    /// Goes up when the listener comes to the home page from another place.
    public private(set) var homeVisits = 1
    /// The search page should put the cursor into its field, and then sets this back.
    public var wantsToType = false

    // What belongs to the window. As a part of the page, it would close when the width changes.

    /// The details of a playlist while the listener changes them.
    public var form: PlaylistForm?
    /// What the listener chooses a genre for.
    public var genreChoice: GenreChoice?
    /// What the playlists page creates.
    public let newPlaylist = NewPlaylist()
    public let deletion = PlaylistDeletion()
    public let downloadRemoval = DownloadRemoval()

    private var paths: [Place: [Destination]] = [:]
    /// What the listener did on the pages that are open. The views of a page come and go with the width of the window.
    @ObservationIgnored private var states: [Place: [Destination: AnyObject]] = [:]

    public init() {}

    public subscript(path place: Place) -> [Destination] {
        get { paths[place, default: []] }
        set {
            paths[place] = newValue
            let closed = states[place]?.filter { !isOpen($0.key, in: place) } ?? [:]
            for page in closed.keys { states[place]?[page] = nil }
            keepSongs(of: closed)
        }
    }

    /// The page in front. nil for one that only a place has, such as the home page.
    public var page: Destination? { self[path: place].last ?? place.page }

    /// Opens a page where the listener is, unless it is the one in front.
    public func open(_ destination: Destination) {
        if self[path: place].last != destination { self[path: place].append(destination) }
    }

    /// Opens the search page itself, ready to type.
    public func search() {
        show([], in: .search)
        wantsToType = true
    }

    /// Closes a page wherever it is open.
    func close(_ page: Destination) {
        for place in paths.keys where self[path: place].contains(page) { self[path: place].removeAll { $0 == page } }
    }

    /// The sections the library has. The one of the downloads comes and goes, but never while the listener is there.
    public func sections(for account: Account) -> [LibrarySection] {
        LibrarySection.allCases.filter { $0 != .downloads || account.hasDownloads || place == .section(.downloads) }
    }

    // MARK: What a page keeps while it is open

    /// A page that opens goes on where the listener left the songs half arranged, in whichever place that was.
    public func playlist(_ id: Playlist.ID, in place: Place) -> PlaylistModel {
        let page = Destination.playlist(id)
        return state(of: page, in: place) {
            let open = states.values.lazy.compactMap { $0[page] as? PlaylistModel }
            return open.first(where: \.isHalfArranged) ?? PlaylistModel(id)
        }
    }

    /// Songs that are half arranged outlast their page. They wait in the place that every playlist has of its own,
    /// until the listener is done with them or cancels.
    private func keepSongs(of closed: [Destination: AnyObject]) {
        for case let model as PlaylistModel in closed.values where model.isHalfArranged {
            let own = state(of: .playlist(model.id), in: .playlist(model.id)) { model }
            // Its page may be there already, and would not notice another model.
            if own.edit == nil { own.edit = model.edit }
        }
    }

    public func favorites(in place: Place) -> FavoritesModel {
        state(of: .section(.favorites), in: place) { FavoritesModel() }
    }

    public func filter(of section: LibrarySection, in place: Place) -> ListFilterModel {
        state(of: .section(section), in: place) { ListFilterModel() }
    }

    public func radio(in place: Place) -> RadioModel {
        state(of: .section(.radio), in: place) { RadioModel() }
    }

    public func listening(in place: Place) -> ListeningModel {
        state(of: .section(.listening), in: place) { ListeningModel() }
    }

    public func recap(of month: CalendarMonth, in place: Place) -> ListeningModel {
        state(of: .recap(month), in: place) { ListeningModel(.month(month)) }
    }

    private func state<State: AnyObject>(of page: Destination, in place: Place, _ new: () -> State) -> State {
        if let state = states[place]?[page] as? State { return state }
        let state = new()
        // A page that was just closed may still be on the screen. It must not leave anything for the next one.
        if isOpen(page, in: place) { states[place, default: [:]][page] = state }
        return state
    }

    private func isOpen(_ page: Destination, in place: Place) -> Bool {
        place.page == page || self[path: place].contains(page)
    }

    // MARK: Changes from outside

    /// The window became narrow or wide, which have different places. The listener stays on the same page.
    public func adapt(toNarrow isNarrow: Bool) {
        switch place {
        case .section(let section) where isNarrow:
            move([.section(section)] + self[path: place], to: .library)
        case .playlist(let playlist) where isNarrow:
            move([.playlist(playlist)] + self[path: place], to: .playlists)
        case .library where !isNarrow:
            if case .section(let section)? = self[path: .library].first {
                move(Array(self[path: .library].dropFirst()), to: .section(section))
            } else {
                move(self[path: .library], to: .section(.albums))
            }
        default: break
        }
    }

    /// A playlist that is gone has no place any more, and no page anywhere.
    public func playlistsChanged(to playlists: [Playlist]) {
        let known = Set(playlists.map(\.id))
        if case .playlist(let id) = place, !known.contains(id) { place = .playlists }
        if let id = form?.model.id, !known.contains(id) { form = nil }
        if let id = deletion.playlist?.id, !known.contains(id) { deletion.isAsking = false }
        for place in paths.keys where self[path: place].contains(where: { $0.isPlaylist(missingFrom: known) }) {
            self[path: place].removeAll { $0.isPlaylist(missingFrom: known) }
        }
        // Last, because a page that closes may leave something here.
        for place in Set(paths.keys).union(states.keys) {
            if case .playlist(let id) = place, !known.contains(id) { (paths[place], states[place]) = (nil, nil) }
        }
    }

    /// The old place still has its path, but what the pages keep belongs to the place where the listener is.
    private func move(_ path: [Destination], to place: Place) {
        let closed = states[place] ?? [:]
        states[place] = states.removeValue(forKey: self.place)
        keepSongs(of: closed)
        show(path, in: place)
    }

    private func show(_ path: [Destination], in place: Place) {
        self[path: place] = path
        self.place = place
    }
}

extension Place {
    /// What is at the bottom of its stack, where that can be a page of another place, too.
    public var page: Destination? {
        switch self {
        case .section(let section): .section(section)
        case .playlist(let id): .playlist(id)
        case .home, .library, .playlists, .search: nil
        }
    }
}

private extension Destination {
    func isPlaylist(missingFrom known: Set<Playlist.ID>) -> Bool {
        if case .playlist(let id) = self { !known.contains(id) } else { false }
    }
}
