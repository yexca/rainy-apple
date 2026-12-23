import SwiftUI

/// `12 songs, 45 min`, or `12 episodes, 5 hr`.
struct SongCount: View {
    let count: Int
    let duration: TimeInterval
    var areEpisodes = false

    var body: some View {
        let number = areEpisodes ? Text("\(count) episodes") : Text("\(count) songs")
        if duration > 0 { Text("\(number), \(duration.lengthText)") } else { number }
    }
}
