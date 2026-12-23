import RainyModel
import RainyScreens
import SwiftUI

/// A library can have hundreds of genres, too many for a menu.
struct GenreChooser: View {
    let genres: Loader<[Genre]>
    let use: GenreUse
    @Binding var genre: String?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            LoadedView(loader: genres) { genres in
                let names = genres.names(for: use, matching: text)
                List {
                    if text.isEmpty { row(Text("All Genres"), chooses: nil) }
                    ForEach(names, id: \.self) { row(Text($0), chooses: $0) }
                }
                .overlay {
                    if names.isEmpty { ContentUnavailableView.search(text: text) }
                }
            } placeholder: {
                RowsPlaceholder()
            }
            #if os(iOS)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Genres")
            .navigationBarTitleDisplayMode(.inline)
            #else
            .searchable(text: $text, prompt: "Search Genres")
            #endif
            .autocorrectionDisabled()
            .navigationTitle("Genre")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(width: 420, height: 480)
        #endif
    }

    private func row(_ title: Text, chooses name: String?) -> some View {
        Button {
            genre = name
            dismiss()
        } label: {
            HStack {
                title
                Spacer()
                if genre == name {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(genre == name ? .isSelected : [])
    }
}
