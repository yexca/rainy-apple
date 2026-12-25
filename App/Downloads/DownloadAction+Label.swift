import RainyScreens
import SwiftUI

extension DownloadAction {
    var title: LocalizedStringResource {
        switch self {
        case .download: "Download"
        case .stop: "Stop Download"
        case .resume: "Resume Download"
        case .retry: "Try Download Again"
        case .remove: "Remove Download"
        }
    }

    var symbol: String {
        switch self {
        case .download: "arrow.down.circle"
        case .stop: "stop.circle"
        case .resume: "play.circle"
        case .retry: "arrow.clockwise"
        case .remove: "trash"
        }
    }
}
