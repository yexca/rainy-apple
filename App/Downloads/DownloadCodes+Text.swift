import RainyKit
import RainyScreens
import SwiftUI

extension DownloadPause {
    var text: LocalizedStringResource {
        switch self {
        case .noAnswer: "The server doesn’t answer. Downloads go on when it’s back."
        case .needsWiFi:
            // A Mac comes here on the hotspot of a phone.
            #if os(macOS)
            "Waiting, because this network is a personal hotspot. Settings can allow it."
            #else
            "Waiting for Wi-Fi. Settings can allow cellular data."
            #endif
        case .lowDataMode: "Waiting, because this network is in Low Data Mode. Settings can allow it."
        case .noSpace: "There isn’t enough free space. 1 GB has to stay free."
        case .noStorage: "This device can’t save files right now."
        case .notAllowed: "Your account may not download songs any more. What’s here stays."
        case .signedOut: "Sign in again to go on with your downloads."
        }
    }
}

extension DownloadObstacle {
    var text: LocalizedStringResource {
        switch self {
        case .demo: "A demo server doesn’t offer downloads."
        case .notAllowed: "Your account may not download songs. An administrator can allow it in Rainy’s web app."
        case .noSpace: DownloadPause.noSpace.text
        case .noStorage: DownloadPause.noStorage.text
        }
    }
}

extension DownloadLoss {
    /// What the listener has to know before they remove a download.
    var text: LocalizedStringResource {
        switch self {
        case .nothing: "The songs stay on your server."
        case .some: "Your server doesn’t have some of this music any more. After this, you can’t download it again."
        case .everything: "Your server doesn’t have it. After this, you can’t download it again."
        }
    }
}

extension DownloadFailure {
    /// What is wrong with a song, in its row.
    var text: LocalizedStringResource {
        switch self {
        case .missing: "The file is missing on the server"
        case .gone: "Not on the server"
        case .unsupported: "This device can’t play the format"
        case .unrecognized: "The file isn’t music"
        case .unplayable: "The file doesn’t play"
        case .removed: "Removed"
        case .refused: "The server refused the download"
        }
    }

    /// The same about several songs of an album or a list.
    func text(count: Int) -> LocalizedStringResource {
        switch self {
        case .missing: "\(count) songs are missing on the server"
        case .gone: "\(count) songs are not on the server"
        case .unsupported: "\(count) songs have a format this device can’t play"
        case .unrecognized: "\(count) songs have a file that isn’t music"
        case .unplayable: "\(count) songs have a file that doesn’t play"
        case .removed: "\(count) songs were removed"
        case .refused: "The server refused \(count) songs"
        }
    }
}
