import RainyPlayer
import RainyScreens
import SwiftUI

/// The picture of what is in the queue.
struct EntryCover: View {
    /// nil when nothing plays.
    let entry: QueueEntry?
    /// About how wide it is drawn, in points.
    let width: CGFloat
    var cornerRadius: CGFloat = 6
    /// Stations stand next to each other in a list, and only their colors tell them apart.
    var isInList = false
    @Environment(AppModel.self) private var app

    var body: some View {
        if case .station(let station) = entry?.content, isInList || !app.mascot.showsIllustrations {
            StationArt(station: station, cornerRadius: cornerRadius)
        } else {
            CoverView(
                cover: entry?.coverArt ?? "", width: width, cornerRadius: cornerRadius, placeholder: entry?.placeholder
            )
        }
    }
}
