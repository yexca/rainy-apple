import SwiftUI

struct NoFavorites: View {
    let title: LocalizedStringResource

    var body: some View {
        ContentUnavailableView {
            Label(String(localized: title), systemImage: "star")
        } description: {
            Text("Tap the star to keep the music you love in one place.")
        }
    }
}
