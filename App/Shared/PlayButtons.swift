import SwiftUI

/// The two large buttons of a page with songs.
struct PlayButtons: View {
    let play: (_ shuffled: Bool) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let isLarge = textSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button { play(false) } label: {
                // In a list, the symbol would have the color of the button behind it.
                Label("Play", systemImage: "play.fill")
                    .foregroundStyle(.white)
                    .frame(maxWidth: isLarge ? .infinity : 160)
            }
            .buttonStyle(.borderedProminent)
            // The accent color of the dark appearance is too light behind white text.
            .tint(Color(.prominentFill))
            Button { play(true) } label: {
                Label("Shuffle", systemImage: "shuffle")
                    .frame(maxWidth: isLarge ? .infinity : 160)
            }
            .buttonStyle(.bordered)
        }
        .labelStyle(.titleAndIcon)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .controlSize(.large)
    }
}
