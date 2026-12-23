import SwiftUI

/// `12 songs, 45 min`.
struct SongCount: View {
    let count: Int
    let duration: TimeInterval

    var body: some View {
        if duration > 0 {
            Text("\(Text("\(count) songs")), \(duration.lengthText)")
        } else {
            Text("\(count) songs")
        }
    }
}
