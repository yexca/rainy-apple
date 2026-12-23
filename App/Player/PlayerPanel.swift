import SwiftUI

enum PlayerPanel: Hashable, CaseIterable {
    case lyrics, queue

    var title: LocalizedStringResource {
        switch self {
        case .lyrics: "Lyrics"
        case .queue: "Queue"
        }
    }

    var symbol: String {
        switch self {
        case .lyrics: "quote.bubble"
        case .queue: "list.bullet"
        }
    }
}
