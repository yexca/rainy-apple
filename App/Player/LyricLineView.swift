import RainyScreens
import SwiftUI

struct LyricLineView: View {
    let line: LyricSheet.Line
    let isActive: Bool
    let isSynced: Bool
    let showsTranslations: Bool
    let seek: () -> Void

    var body: some View {
        if isSynced {
            Button(action: seek) { text }
                .buttonStyle(.plain)
                .opacity(isActive ? 1 : 0.5)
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
                        .foregroundStyle(.secondary)
                }
            }
        }
        .font(isSynced ? .title2.bold() : .body)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}
