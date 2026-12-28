import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

/// The library with its navigation and the player.
struct MainView: View {
    let account: Account

    @State private var navigator = Navigator()
    @State private var presentation = PlayerPresentation()
    @State private var covers = CoverStore()
    @State private var colors = WindowColors()
    #if os(macOS)
    @State private var front = FrontPage()
    #endif
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height

    /// A large iPhone on its side is wide, but has no sidebar. Its tab bar would put most of the places of a wide
    /// window into a list of its own, whose back button would stand next to the one of the page.
    private var isNarrow: Bool { width == .compact || height == .compact }
    private var playlists: [Playlist] { account.playlists.value ?? [] }
    private var page: Destination? {
        #if os(macOS)
        front.page
        #else
        navigator.page
        #endif
    }

    var body: some View {
        TabView(selection: $navigator.place) {
            Tab("Home", systemImage: "house", value: .home) { PageStack(place: .home) }
            // Hiding the other tabs is not enough: two tabs of one place confuse the selection.
            if isNarrow {
                Tab("Library", systemImage: "square.stack", value: .library) { PageStack(place: .library) }
                Tab("Playlists", systemImage: "music.note.list", value: .playlists) { PageStack(place: .playlists) }
            }
            Tab("Search", systemImage: "magnifyingglass", value: .search, role: .search) { PageStack(place: .search) }
            if !isNarrow {
                TabSection("Library") {
                    ForEach(navigator.sections(for: account), id: \.self) { section in
                        Tab(section.title, systemImage: section.symbol, value: Place.section(section)) {
                            PageStack(place: .section(section))
                        }
                    }
                }
                TabSection("Playlists") {
                    Tab("All Playlists", systemImage: "square.grid.2x2", value: Place.playlists) {
                        PageStack(place: .playlists)
                    }
                    ForEach(playlists) { playlist in
                        Tab(playlist.name, systemImage: "music.note.list", value: Place.playlist(playlist.id)) {
                            PageStack(place: .playlist(playlist.id))
                        }
                    }
                }
                .defaultVisibility(.hidden, for: .tabBar)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .playerChrome(presentation)
        .hasCompanion(isNarrow: isNarrow)
        // Before the sheets, which look as usual.
        .showsColors(of: colors)
        .choosesPlaylists()
        .showsSegments()
        .sharesSongs()
        .sheet(item: $navigator.form) { PlaylistDetailsForm(form: $0) }
        .sheet(item: $navigator.genreChoice) { GenreChooser(choice: $0) }
        .namesPlaylist(navigator.newPlaylist) { Task { await navigator.newPlaylist.create(for: account) } }
        .deletesPlaylist(navigator.deletion)
        .removesDownloads(navigator)
        .signsInAgain()
        .dismissesNotices()
        .opensSearchWithKeys()
        .followsCovers(colors, page: page)
        .preparesPlayerColors()
        .environment(navigator)
        .environment(presentation)
        .environment(covers)
        .environment(colors)
        #if os(macOS)
        .environment(front)
        #endif
        .environment(\.openPage, OpenPage(navigator, presentation))
        .focusedSceneValue(\.openPage, OpenPage(navigator, presentation))
        .background(ActivityReporter { account.player.noteActivity() })
        .task(id: account.playlistsVersion) { await account.loadPlaylists() }
        .onChange(of: isNarrow, initial: true) { navigator.adapt(toNarrow: isNarrow) }
        .onChange(of: account.knownPlaylists) { _, playlists in
            if let playlists { navigator.playlistsChanged(to: playlists) }
        }
    }
}
