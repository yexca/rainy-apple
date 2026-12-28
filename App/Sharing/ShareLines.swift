import RainyScreens
import SwiftUI

/// The lines of the lyrics to choose from.
struct ShareLines: View {
    @Bindable var model: ShareModel

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if model.hasTranslations { Toggle("Show Translation", isOn: $model.showsTranslations) }
                Section {
                    ForEach(model.lines) { line in
                        Button { model.toggle(line) } label: { row(line) }
                            .buttonStyle(.plain)
                            .disabled(!model.canChoose(line))
                            .accessibilityAddTraits(isChosen(line) ? .isSelected : [])
                    }
                } header: {
                    Text("Choose up to \(ShareModel.maxLines) lines")
                }
            }
            .onAppear {
                if let first = model.lines.first(where: isChosen) { proxy.scrollTo(first.id, anchor: .center) }
            }
        }
    }

    private func isChosen(_ line: LyricSheet.Line) -> Bool { model.chosen.contains(line.id) }

    private func row(_ line: LyricSheet.Line) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                LyricText(text: line.text)
                if model.showsTranslations {
                    ForEach(line.translations, id: \.self) { translation in
                        LyricText(text: translation)
                            .font(.footnote)
                            .foregroundStyle(.quiet)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: isChosen(line) ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isChosen(line) ? AnyShapeStyle(.tint) : AnyShapeStyle(.quiet))
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
    }
}
