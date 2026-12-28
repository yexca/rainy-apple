import RainyModel
import RainyScreens
import SwiftUI

/// The songs of an album with a title for each disc when there are several.
struct DiscSections<Row: View>: View {
    let tracks: [Track]
    @ViewBuilder let row: (Track) -> Row

    var body: some View {
        let discs = Disc.discs(of: tracks)
        if discs.count > 1 {
            ForEach(discs) { disc in
                PageSection { ForEach(disc.tracks, content: row) } title: { DiscTitle(disc: disc) }
            }
        } else {
            ForEach(tracks, content: row)
        }
    }
}
