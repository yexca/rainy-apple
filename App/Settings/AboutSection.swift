import SwiftUI

/// The way to the licenses of what is part of the app.
struct AboutSection: View {
    #if os(macOS)
    @State private var isShowing = false
    #endif

    var body: some View {
        Section {
            #if os(macOS)
            // The window has no pages.
            Button("Acknowledgements") { isShowing = true }
                .sheet(isPresented: $isShowing) { AcknowledgementsSheet() }
            #else
            NavigationLink("Acknowledgements") {
                AcknowledgementsView()
                    .coverColoredPage()
            }
            #endif
        } header: {
            Text("About")
                .foregroundStyle(.sectionTitle)
        }
    }
}

#if os(macOS)
private struct AcknowledgementsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AcknowledgementsView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
        // It has the background of any other sheet.
        .environment(\.coverPalette, nil)
        .frame(width: 480, height: 420)
    }
}
#endif
