import RainyModel
import RainyScreens
import SwiftUI

/// The songs inside one file.
struct SegmentsView: View {
    @Environment(Account.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var model: SegmentsModel

    init(track: Track) { _model = State(initialValue: SegmentsModel(track)) }

    var body: some View {
        NavigationStack {
            LoadedView(loader: model.loader) { segments in
                if segments.isEmpty {
                    ContentUnavailableView("No Songs in This File", systemImage: "music.note.list")
                } else {
                    List {
                        Group {
                            header
                                .listRowSeparator(.hidden)
                            ForEach(segments, id: \.position) { SegmentRow(segment: $0, model: model) }
                        }
                        // The rows would be lighter than the sheet around them.
                        .listRowBackground(Color.clear)
                    }
                    .pageList()
                }
            } placeholder: {
                RowsPlaceholder()
            }
            .navigationTitle("Songs in This File")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .confirmsInCover()
                }
            }
        }
        .task(id: account.version) { await model.load(from: account) }
        .environment(\.roomForMascot, .none)
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(width: 460, height: 520)
        #endif
        .showsNotices()
        // The window cannot ask while it shows this list.
        .signsInAgain()
    }

    private var header: some View {
        let isLarge = textSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 12) {
            Text(model.track.title)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            layout {
                PlayButton(title: "Play All") { model.playAll(with: account) }
                    .disabled(!account.canPlay(model.track))
                Button { model.addToQueue(with: account) } label: {
                    Label("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward")
                        .labelStyle(.titleAndIcon)
                        .frame(maxWidth: isLarge ? .infinity : 200)
                }
                .buttonStyle(.bordered)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .controlSize(.large)
        }
        .padding(.vertical, 4)
    }
}
