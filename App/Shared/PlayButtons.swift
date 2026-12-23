import SwiftUI

/// The two large buttons of a page with songs.
struct PlayButtons: View {
    let play: (_ shuffled: Bool) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let isLarge = textSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            PlayButton(title: "Play") { play(false) }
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
