import SwiftUI

struct NoFavorites: View {
    let title: LocalizedStringResource

    var body: some View {
        BlankPage(
            title, symbol: "star", pose: .empty, description: "Tap the star to keep the music you love in one place."
        )
    }
}
