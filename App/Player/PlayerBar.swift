#if os(macOS)
import SwiftUI

/// The player at the bottom of the Mac's window. It never asks for more room than a page has.
struct PlayerBar: View {
    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(PlayerBarContent.Detail.allCases, id: \.self) { PlayerBarContent(detail: $0) }
        }
        .frame(height: 60)
        .frame(maxWidth: 1000)
        .onGlass()
        .glassEffect()
    }
}
#endif
