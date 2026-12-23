import SwiftUI

/// The most prominent button of a page with songs.
struct PlayButton: View {
    let title: LocalizedStringResource
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Button(action: action) {
            // In a list, the symbol would have the color of the button behind it.
            Label(String(localized: title), systemImage: "play.fill")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.white)
                .frame(maxWidth: textSize.isAccessibilitySize ? .infinity : 160)
        }
        .buttonStyle(.borderedProminent)
        // The accent color of the dark appearance is too light behind white text.
        .tint(Color(.prominentFill))
    }
}
