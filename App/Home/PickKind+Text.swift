import Foundation
import RainyScreens

extension PickKind {
    var title: LocalizedStringResource {
        switch self {
        case .quick: "Quick Picks"
        case .tryNew: "Try New"
        case .onRepeat: "On Repeat"
        case .rediscover: "Rediscover"
        }
    }
}

extension PickReason {
    var text: String {
        switch self {
        case .newArtist: String(localized: "New artist")
        case .rareArtist: String(localized: "Rarely played artist")
        case .newGenre(let genre): String(localized: "New genre: \(genre)")
        case .rareGenre(let genre): String(localized: "Rarely played genre: \(genre)")
        }
    }
}
