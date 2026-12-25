import RainyScreens
import SwiftUI

/// Where the mascot is to be seen.
struct MascotSection: View {
    @Bindable var app: AppModel
    @Environment(\.dynamicTypeSize) private var textSize

    /// No window of an iPhone has room for her.
    private var hasCompanion: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom != .phone
        #else
        true
        #endif
    }

    private var introduction: LocalizedStringResource {
        if hasCompanion {
            """
            Rainy’s mascot keeps you company on empty pages, errors and the sign-in screen, and listens along \
            from the corner.
            """
        } else {
            "Rainy’s mascot keeps you company on empty pages, errors and the sign-in screen."
        }
    }

    var body: some View {
        Section {
            HStack(spacing: 16) {
                if !textSize.isAccessibilitySize {
                    MascotPicture(.settings)
                        .frame(height: 100)
                }
                Text(introduction)
                    .font(.subheadline)
                    .foregroundStyle(.quiet)
            }
            // The line would only begin where the text does.
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            Toggle(isOn: $app.mascot.showsIllustrations) {
                Text("Illustrations")
                Text("Show the mascot in place of missing covers, and on empty, error, and sign-in screens.")
                    .foregroundStyle(.sectionTitle)
            }
            if hasCompanion {
                Toggle(isOn: $app.mascot.showsCompanion) {
                    Text("Corner Companion")
                    Text("Show her in the bottom-right corner. She reacts to playback.")
                        .foregroundStyle(.sectionTitle)
                }
            }
        } header: {
            Text("Mascot")
                .foregroundStyle(.sectionTitle)
        }
    }
}
