import Testing
@testable import RainyModel
@testable import RainyScreens

@MainActor
struct NavigatorTests {
    private let navigator = Navigator()

    @Test func everyPlaceKeepsItsPages() {
        navigator.open(.album("a1"))
        navigator.open(.album("a1"))
        navigator.place = .search
        navigator.open(.artist("r1"))
        navigator.place = .home
        #expect(navigator[path: .home] == [.album("a1")])
        #expect(navigator[path: .search] == [.artist("r1")])
    }

    @Test func searchingLeavesWhatWasFoundBefore() {
        navigator.place = .search
        navigator.open(.artist("r1"))
        navigator.place = .home
        navigator.search()
        #expect(navigator.place == .search)
        #expect(navigator[path: .search].isEmpty)
        #expect(navigator.wantsToType)
    }

    @Test func aNarrowWindowShowsTheSamePage() {
        navigator.place = .section(.artists)
        navigator.open(.artist("r1"))
        navigator.adapt(toNarrow: true)
        #expect(navigator.place == .library)
        #expect(navigator[path: .library] == [.section(.artists), .artist("r1")])
        navigator.adapt(toNarrow: false)
        #expect(navigator.place == .section(.artists))
        #expect(navigator[path: .section(.artists)] == [.artist("r1")])
    }

    @Test func aPlaylistOfTheSidebar() {
        navigator.place = .playlist("p1")
        navigator.open(.album("a1"))
        navigator.adapt(toNarrow: true)
        #expect(navigator.place == .playlists)
        #expect(navigator[path: .playlists] == [.playlist("p1"), .album("a1")])
    }

    @Test func theLibraryListHasNoPlaceInAWideWindow() {
        navigator.place = .library
        navigator.adapt(toNarrow: false)
        #expect(navigator.place == .section(.albums))
    }

    @Test func aDeletedPlaylistIsLeft() {
        navigator.place = .playlist("p1")
        navigator.playlistsChanged(to: [])
        #expect(navigator.place == .playlists)
    }

    @Test func aDeletedPlaylistHasNoPageAnywhere() {
        let kept = Playlist(id: "p2")
        navigator.place = .search
        navigator.open(.playlist("p1"))
        navigator.open(.album("a1"))
        navigator.place = .playlist("p1")
        navigator.open(.artist("r1"))
        navigator.place = .playlists
        navigator.open(.playlist("p2"))
        navigator.open(.artist("r1"))
        navigator.open(.playlist("p1"))
        navigator.playlistsChanged(to: [kept])
        #expect(navigator.place == .playlists)
        #expect(navigator[path: .playlists] == [.playlist("p2"), .artist("r1")])
        #expect(navigator[path: .search] == [.album("a1")])
        #expect(navigator[path: .playlist("p1")].isEmpty)
    }

    /// The home page picks other songs for a visit, so nothing else may count as one.
    @Test func onlyComingFromAnotherPlaceIsAVisit() {
        let home = navigator.home
        navigator.open(.mix(.daily))
        navigator[path: .home] = []
        navigator.place = .home
        navigator.adapt(toNarrow: true)
        navigator.adapt(toNarrow: false)
        #expect(navigator.homeVisits == 1)
        navigator.place = .search
        #expect(navigator.homeVisits == 1)
        navigator.place = .home
        #expect(navigator.homeVisits == 2)
        #expect(navigator.home === home)
    }

    // MARK: What a page keeps while it is open

    /// Everything the listener did there is in these objects.
    @Test func aPageKeepsWhatTheListenerDidWhenTheWidthChanges() {
        navigator.place = .section(.songs)
        let filter = navigator.filter(of: .songs, in: .section(.songs))
        navigator.open(.album("a1"))
        navigator.adapt(toNarrow: true)
        #expect(navigator.filter(of: .songs, in: .library) === filter)
        navigator.adapt(toNarrow: false)
        #expect(navigator.filter(of: .songs, in: .section(.songs)) === filter)

        navigator.place = .playlist("p1")
        let playlist = navigator.playlist("p1", in: .playlist("p1"))
        navigator.adapt(toNarrow: true)
        #expect(navigator.playlist("p1", in: .playlists) === playlist)
        navigator.adapt(toNarrow: false)
        #expect(navigator.playlist("p1", in: .playlists) === playlist)
    }

    @Test func theRadioPageStaysAtItsStationsUntilItIsClosed() {
        navigator.place = .section(.radio)
        #expect(navigator.radio(in: .section(.radio)).column == .programs)
        navigator.radio(in: .section(.radio)).column = .stations
        navigator.adapt(toNarrow: true)
        #expect(navigator.radio(in: .library).column == .stations)
        navigator.adapt(toNarrow: false)
        #expect(navigator.radio(in: .section(.radio)).column == .stations)
        navigator.adapt(toNarrow: true)
        navigator[path: .library] = []
        navigator.open(.section(.radio))
        #expect(navigator.radio(in: .library).column == .programs)
    }

    @Test func aPageKeepsWhatTheListenerDidWhileAnotherPlaceIsShown() {
        navigator.place = .section(.songs)
        let filter = navigator.filter(of: .songs, in: .section(.songs))
        navigator.place = .section(.albums)
        #expect(navigator.filter(of: .albums, in: .section(.albums)) !== filter)
        navigator.place = .section(.songs)
        #expect(navigator.filter(of: .songs, in: .section(.songs)) === filter)
    }

    @Test func aPageStartsAnewAfterItWasClosed() {
        navigator.place = .library
        navigator.open(.section(.songs))
        let filter = navigator.filter(of: .songs, in: .library)
        navigator[path: .library] = []
        // The page asks once more while it slides away.
        let closing = navigator.filter(of: .songs, in: .library)
        navigator.open(.section(.songs))
        let next = navigator.filter(of: .songs, in: .library)
        #expect(next !== filter)
        #expect(next !== closing)
        #expect(navigator.filter(of: .songs, in: .library) === next)
    }

    /// The place from before still has its pages. They must not bring back what was closed since.
    @Test func aPageThatWasClosedInANarrowWindowIsNewInAWideOne() {
        navigator.place = .section(.songs)
        let filter = navigator.filter(of: .songs, in: .section(.songs))
        navigator.open(.playlist("p1"))
        let playlist = navigator.playlist("p1", in: .section(.songs))
        navigator.adapt(toNarrow: true)
        navigator[path: .library] = []
        navigator.adapt(toNarrow: false)
        navigator.place = .section(.songs)
        #expect(navigator.filter(of: .songs, in: .section(.songs)) !== filter)
        #expect(navigator.playlist("p1", in: .section(.songs)) !== playlist)
    }

    @Test func searchingClosesThePagesThatWereFound() {
        navigator.place = .search
        navigator.open(.playlist("p1"))
        let playlist = navigator.playlist("p1", in: .search)
        navigator.search()
        navigator.open(.playlist("p1"))
        #expect(navigator.playlist("p1", in: .search) !== playlist)
    }

    @Test func everyPlaceAndEveryWindowHasItsOwn() {
        let other = Navigator()
        for navigator in [navigator, other] {
            for place in [Place.playlists, .search] {
                navigator.place = place
                navigator.open(.playlist("p1"))
            }
        }
        let page = navigator.playlist("p1", in: .search)
        #expect(navigator.playlist("p1", in: .playlists) !== page)
        #expect(other.playlist("p1", in: .search) !== page)
        other[path: .search] = []
        #expect(navigator.playlist("p1", in: .search) === page)
    }

    @Test func aDeletedPlaylistKeepsNothing() {
        let kept = Playlist(id: "p2")
        navigator.place = .search
        navigator.open(.playlist("p1"))
        let page = navigator.playlist("p1", in: .search)
        let entry = navigator.playlist("p1", in: .playlist("p1"))
        let stays = navigator.playlist("p2", in: .playlist("p2"))
        navigator.form = PlaylistForm(Playlist(id: "p1"), of: page)
        navigator.playlistsChanged(to: [Playlist(id: "p1"), kept])
        #expect(navigator.form != nil)
        navigator.playlistsChanged(to: [kept])
        #expect(navigator.form == nil)
        navigator.open(.playlist("p1"))
        #expect(navigator.playlist("p1", in: .search) !== page)
        #expect(navigator.playlist("p1", in: .playlist("p1")) !== entry)
        #expect(navigator.playlist("p2", in: .playlist("p2")) === stays)
    }

    @Test func aFormStaysOpenWhenTheWidthChanges() {
        navigator.place = .playlist("p1")
        let form = PlaylistForm(Playlist(id: "p1"), of: navigator.playlist("p1", in: .playlist("p1")))
        navigator.form = form
        navigator.adapt(toNarrow: true)
        #expect(navigator.form === form)
        #expect(navigator.playlist("p1", in: .playlists) === form.model)
    }
}
