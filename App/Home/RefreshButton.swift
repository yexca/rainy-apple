import SwiftUI

/// Gets other content for a shelf, next to its title.
struct RefreshButton: View {
    let title: LocalizedStringResource
    let action: () async -> Void
    @State private var isBusy = false

    #if os(macOS)
    private static let size = 28.0
    #else
    private static let size = 44.0
    #endif

    var body: some View {
        Button(String(localized: title), systemImage: "arrow.clockwise") {
            isBusy = true
            Task {
                await action()
                isBusy = false
            }
        }
        .disabled(isBusy)
        .buttonStyle(.icon(size: Self.size, isQuiet: true))
        // The symbol ends where the page does, and the title stays as high as the others.
        .padding(.vertical, (22 - Self.size) / 2)
        .padding(.trailing, (16 - Self.size) / 2)
    }
}
