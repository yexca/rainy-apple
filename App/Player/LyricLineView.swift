import RainyScreens
import SwiftUI

struct LyricLineView: View {
    let line: LyricSheet.Line
    let isActive: Bool
    let isSynced: Bool
    let showsTranslations: Bool
    let seek: () -> Void
    @Environment(\.coverPalette) private var palette

    var body: some View {
        if isSynced {
            // On the colors of a cover, half of the opacity would be too little.
            Button(action: seek) {
                text.foregroundStyle(isActive || palette == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.quiet))
            }
            .buttonStyle(.plain)
            .opacity(isActive || palette != nil ? 1 : 0.5)
            .accessibilityAddTraits(isActive ? .isSelected : [])
            .accessibilityHint("Plays from here")
        } else {
            text.textSelection(.enabled)
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 4) {
            if line.text.isEmpty {
                Text(verbatim: "♪")
                    .accessibilityLabel("Instrumental")
            } else {
                LyricText(text: line.text)
            }
            if showsTranslations {
                ForEach(line.translations, id: \.self) { translation in
                    LyricText(text: translation)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.quiet)
                }
            }
        }
        .font(isSynced ? .title2.bold() : .body)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}
