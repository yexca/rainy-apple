import RainyScreens
import SwiftUI

/// Where a cover is not there: the mascot, or a symbol for who wants no illustrations.
struct MissingCover: View {
    let symbol: String
    /// nil for the symbol.
    let art: PlaceholderArt?
    /// The cover may still come. The mascot would only flash.
    let isLoading: Bool
    @Environment(AppModel.self) private var app

    private var shownArt: PlaceholderArt? { app.mascot.showsIllustrations ? art : nil }

    var body: some View {
        if let shownArt, !isLoading {
            MascotPicture(shownArt.picture)
        } else {
            Rectangle()
                .fill(Color.accentColor.opacity(0.22).gradient)
                .overlay {
                    if shownArt == nil {
                        Image(systemName: symbol)
                            .resizable()
                            .scaledToFit()
                            .scaleEffect(0.36)
                            .foregroundStyle(Color.accentColor.opacity(0.75))
                    }
                }
        }
    }
}
