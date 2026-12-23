import Foundation
import RainyScreens

extension AlbumSort {
    var title: LocalizedStringResource {
        switch self {
        case .recent: "Recently Added"
        case .name: "Title"
        case .artist: "Artist"
        case .year: "Year"
        case .played: "Recently Played"
        case .frequent: "Most Played"
        case .starred: "Recently Favorited"
        case .random: "Random"
        }
    }
}

extension SongSort {
    var title: LocalizedStringResource {
        switch self {
        case .title: "Title"
        case .artist: "Artist"
        case .album: "Album"
        case .recent: "Recently Added"
        case .year: "Year"
        case .duration: "Duration"
        case .frequent: "Most Played"
        case .played: "Recently Played"
        case .starred: "Recently Favorited"
        }
    }
}

extension ArtistSort {
    var title: LocalizedStringResource {
        switch self {
        case .name: "Name"
        case .albumCount: "Number of Albums"
        case .songCount: "Number of Songs"
        case .recent: "Recently Added"
        case .frequent: "Most Played"
        case .played: "Recently Played"
        }
    }
}
