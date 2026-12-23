import RainyPlayer
import SwiftUI

/// The picture of what is in the queue.
struct EntryCover: View {
    /// nil when nothing plays.
    let entry: QueueEntry?
    /// About how wide it is drawn, in points.
    let width: CGFloat
    var cornerRadius: CGFloat = 6

    var body: some View {
        if case .station(let station) = entry?.content {
            StationArt(station: station, cornerRadius: cornerRadius)
        } else {
            CoverView(cover: entry?.coverArt ?? "", width: width, cornerRadius: cornerRadius)
        }
    }
}
