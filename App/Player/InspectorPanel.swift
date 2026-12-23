#if os(macOS)
import SwiftUI

/// The queue or the lyrics next to the library.
struct InspectorPanel: View {
    @Bindable var presentation: PlayerPresentation

    var body: some View {
        VStack(spacing: 0) {
            Picker("Side Panel", selection: $presentation.inspected) {
                ForEach(PlayerPanel.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding()
            switch presentation.inspected {
            case .queue: QueueView()
            case .lyrics: LyricsView()
            }
        }
    }
}
#endif
