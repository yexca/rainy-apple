import SwiftUI

/// The most prominent button of a page with songs.
struct PlayButton: View {
    let title: LocalizedStringResource
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    #if os(macOS)
    @Environment(\.appearsActive) private var appearsActive
    #endif

    /// A window in the background shows the button in gray, where only the color of the text itself can be read.
    private var textStyle: AnyShapeStyle {
        #if os(macOS)
        if !appearsActive { return AnyShapeStyle(.primary) }
        #endif
        return AnyShapeStyle(.white)
    }

    var body: some View {
        Button(action: action) {
            // In a list, the symbol would have the color of the button behind it.
            Label(String(localized: title), systemImage: "play.fill")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(textStyle)
                .frame(maxWidth: textSize.isAccessibilitySize ? .infinity : 160)
        }
        .buttonStyle(.borderedProminent)
        // The accent color of the dark appearance is too light behind white text.
        .filledByCover(otherwise: Color(.prominentFill))
    }
}
