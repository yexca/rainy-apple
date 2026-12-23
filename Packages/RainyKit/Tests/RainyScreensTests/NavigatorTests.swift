import RainyModel
import Testing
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
}
