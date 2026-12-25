import SwiftUI

/// What the mascot does on a page.
enum MascotPose {
    /// There is nothing here yet.
    case empty
    /// It cannot be found.
    case lost
    case offline, forbidden, report, happy, welcome, settings

    var picture: ImageResource {
        switch self {
        case .empty: .Mascot.empty
        case .lost: .Mascot.lost
        case .offline: .Mascot.offline
        case .forbidden: .Mascot.forbidden
        case .report: .Mascot.report
        case .happy: .Mascot.happy
        case .welcome: .Mascot.welcome
        case .settings: .Mascot.settings
        }
    }
}
