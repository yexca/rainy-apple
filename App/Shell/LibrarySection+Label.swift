import RainyScreens
import SwiftUI

extension LibrarySection {
    var title: LocalizedStringResource {
        switch self {
        case .albums: "Albums"
        case .artists: "Artists"
        case .songs: "Songs"
        case .favorites: "Favorites"
        case .downloads: "Downloaded"
        case .listening: "Listening"
        case .radio: "Radio"
        }
    }

    var symbol: String {
        switch self {
        case .albums: "square.stack"
        case .artists: "music.microphone"
        case .songs: "music.note"
        case .favorites: "star"
        case .downloads: "arrow.down.circle"
        case .listening: "chart.bar"
        case .radio: "dot.radiowaves.left.and.right"
        }
    }
}
