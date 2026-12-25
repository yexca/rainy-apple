import RainyScreens
import SwiftUI

extension PlaceholderArt {
    var picture: ImageResource {
        switch self {
        case .cover(0): .Mascot.cover1
        case .cover(1): .Mascot.cover2
        case .cover: .Mascot.cover3
        case .artist: .Mascot.artist
        case .playlist: .Mascot.playlist
        case .station: .Mascot.station
        }
    }

    /// For the lock screen.
    var image: CGImage? {
        #if os(macOS)
        NSImage(resource: picture).cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        UIImage(resource: picture).cgImage
        #endif
    }
}

extension EnvironmentValues {
    /// Stands in for the covers of a view that do not say themselves what does.
    @Entry var placeholderArt: PlaceholderArt?
}
