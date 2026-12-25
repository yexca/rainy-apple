import Foundation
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

    @Test func thePageInFrontIsTheOneOfThePlaceOrTheLastOnTop() {
        #expect(navigator.page == nil)
        navigator.open(.album("a1"))
        #expect(navigator.page == .album("a1"))
        navigator.place = .playlist("p1")
        #expect(navigator.page == .playlist("p1"))
        navigator.open(.artist("r1"))
        #expect(navigator.page == .artist("r1"))
        navigator[path: .playlist("p1")] = []
        #expect(navigator.page == .playlist("p1"))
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

    @Test func theListeningReportKeepsItsPeriodUntilItIsClosed() {
        navigator.place = .section(.listening)
        let model = navigator.listening(in: .section(.listening))
        #expect(model.period == .days(30))
        (model.period, model.column, model.measure) = (.year(2025), .history, .hours)
        navigator.adapt(toNarrow: true)
        #expect(navigator.listening(in: .library) === model)
        navigator.adapt(toNarrow: false)
        #expect(navigator.listening(in: .section(.listening)) === model)
        navigator.adapt(toNarrow: true)
        navigator[path: .library] = []
        navigator.open(.section(.listening))
        #expect(navigator.listening(in: .library).period == .days(30))
    }

    @Test func aRecapOpensWithItsMonth() {
        let month = CalendarMonth(year: 2026, month: 9)
        navigator.open(.recap(month))
        let model = navigator.recap(of: month, in: .home)
        #expect(model.period == .month(month))
        model.period = .days(7)
        navigator.adapt(toNarrow: true)
        #expect(navigator.recap(of: month, in: .home) === model)
        navigator[path: .home] = []
        navigator.open(.recap(month))
        #expect(navigator.recap(of: month, in: .home).period == .month(month))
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

    @Test func theFavoritesStayAtTheirColumnUntilTheyAreClosed() {
        navigator.place = .section(.favorites)
        let model = navigator.favorites(in: .section(.favorites))
        #expect(model.column == .songs)
        model.column = .artists
        navigator.open(.artist("r1"))
        navigator.adapt(toNarrow: true)
        #expect(navigator.favorites(in: .library) === model)
        navigator.adapt(toNarrow: false)
        #expect(navigator.favorites(in: .section(.favorites)) === model)
        navigator.adapt(toNarrow: true)
        navigator[path: .library] = []
        navigator.open(.section(.favorites))
        #expect(navigator.favorites(in: .library).column == .songs)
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

    @Test func theQuestionBeforeDeletingStaysUntilThePlaylistIsGone() {
        navigator.place = .playlist("p1")
        navigator.deletion.ask(about: Playlist(id: "p1"))
        navigator.adapt(toNarrow: true)
        navigator.playlistsChanged(to: [Playlist(id: "p1")])
        #expect(navigator.deletion.isAsking)
        #expect(navigator.deletion.playlist?.id == "p1")
        navigator.playlistsChanged(to: [Playlist(id: "p2")])
        #expect(!navigator.deletion.isAsking)
    }

    @Test func aGenreIsChosenForThePageOfBefore() {
        navigator.place = .section(.albums)
        navigator.genreChoice = GenreChoice(for: navigator.filter(of: .albums, in: .section(.albums)), of: .albums)
        navigator.adapt(toNarrow: true)
        navigator.genreChoice?.filter.genre = "Jazz"
        #expect(navigator.filter(of: .albums, in: .library).filter.genre == "Jazz")
    }

    // MARK: Songs that are half arranged

    /// The page of a playlist in a place, with its songs in another order than the server has.
    private func arrange(_ id: Playlist.ID, in place: Place) -> PlaylistModel {
        let page = navigator.playlist(id, in: place)
        let rows = [Track(id: "t1"), Track(id: "t2")].map {
            PlaylistRow(id: PlaylistRow.ID(track: $0.id, occurrence: 0), track: $0)
        }
        page.edit = PlaylistEdit(rows)
        page.edit?.move(IndexSet(integer: 1), before: 0)
        return page
    }

    private func order(_ page: PlaylistModel) -> [Track.ID]? { page.edit?.rows.map(\.track.id) }

    @Test func anotherPlaylistInANarrowWindowDoesNotEndThem() {
        navigator.place = .playlist("p1")
        let page = arrange("p1", in: .playlist("p1"))
        navigator.place = .playlist("p2")
        _ = navigator.playlist("p2", in: .playlist("p2"))
        navigator.adapt(toNarrow: true)
        #expect(navigator[path: .playlists] == [.playlist("p2")])
        #expect(navigator.playlist("p2", in: .playlists).edit == nil)

        navigator[path: .playlists] = [.playlist("p1")]
        #expect(navigator.playlist("p1", in: .playlists) === page)
        page.edit = nil
        navigator[path: .playlists] = []
        navigator.open(.playlist("p1"))
        #expect(navigator.playlist("p1", in: .playlists).edit == nil)
    }

    /// The pages of the sidebar's playlist take the place of these.
    @Test func theyOutlastThePageUnderAllPlaylists() {
        navigator.place = .playlists
        navigator.open(.playlist("p1"))
        _ = arrange("p1", in: .playlists)
        navigator.place = .playlist("p2")
        navigator.adapt(toNarrow: true)
        #expect(navigator[path: .playlists] == [.playlist("p2")])
        navigator[path: .playlists] = [.playlist("p1")]
        #expect(order(navigator.playlist("p1", in: .playlists)) == ["t2", "t1"])
        navigator.adapt(toNarrow: false)
        #expect(order(navigator.playlist("p1", in: .playlist("p1"))) == ["t2", "t1"])
    }

    @Test func theyOutlastAPageThatClosesAlsoWhereThePlaylistIsOpen() {
        let sidebar = navigator.playlist("p1", in: .playlist("p1"))
        navigator.place = .search
        navigator.open(.playlist("p1"))
        _ = arrange("p1", in: .search)
        navigator.open(.artist("r1"))
        #expect(sidebar.edit == nil)
        navigator.search()
        #expect(navigator.playlist("p1", in: .playlist("p1")) === sidebar)
        #expect(order(sidebar) == ["t2", "t1"])
    }

    @Test func anOrderThatDidNotChangeEndsWithThePage() {
        navigator.place = .search
        navigator.open(.playlist("p1"))
        navigator.playlist("p1", in: .search).startEditing()
        navigator.search()
        #expect(navigator.playlist("p1", in: .playlist("p1")).edit == nil)
    }

    @Test func theyEndWithTheirPlaylist() {
        navigator.place = .search
        navigator.open(.playlist("p1"))
        _ = arrange("p1", in: .search)
        navigator.playlistsChanged(to: [Playlist(id: "p2")])
        #expect(navigator.playlist("p1", in: .playlist("p1")).edit == nil)
    }
}
