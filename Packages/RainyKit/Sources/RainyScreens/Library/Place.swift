import RainyKit
import RainyModel

/// What the tab bar and the sidebar lead to.
public enum Place: Hashable, Sendable {
    case home
    /// The list of library sections. Only a narrow window has it: a wide one lists the sections themselves.
    case library
    case section(LibrarySection)
    case playlists
    case playlist(Playlist.ID)
    case search
}

public enum LibrarySection: Hashable, CaseIterable, Sendable {
    case albums, artists, songs, favorites, downloads, listening, radio
}

/// A page that opens on top of another one.
public enum Destination: Hashable, Sendable {
    case section(LibrarySection)
    case album(Album.ID)
    case artist(Artist.ID)
    case playlist(Playlist.ID)
    case mix(Mix.Kind)
    /// An album or a playlist that only this device still has.
    case download(DownloadTarget)
    /// The listening report of a month that is over, as the home page suggests it.
    case recap(CalendarMonth)
}
