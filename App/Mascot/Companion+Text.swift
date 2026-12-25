import Foundation
import RainyScreens

extension Companion.Line {
    var text: LocalizedStringResource {
        switch self {
        case .listening(let title): "Listening to “\(title)” with you ♪"
        case .asleep: "Zzz… play something to wake me up."
        case .whatToPlay: "What shall we listen to today?"
        case .rainyDays: "Rainy days are for music."
        case .yourLibrary: "Your library, your rules ♪"
        case .spaceKey: "Press Space to play or pause."
        }
    }
}
