import RainyScreens
import SwiftUI

/// Makes a picture of a song or of its lyrics. It is made here, and goes where the listener sends it.
struct ShareSheet: View {
    @Environment(Account.self) private var account
    @Environment(CoverStore.self) private var covers
    @Environment(\.dismiss) private var dismiss
    @State private var model: ShareModel
    @State private var look: Look?
    @State private var picture: CGImage?

    /// The cover and its colors, once both are known.
    private struct Look {
        let cover: CGImage?
        let palette: CoverPalette
    }

    private struct Drawing: Hashable {
        let card: ShareCard?
        let hasLook: Bool
    }

    init(song: SongToShare) { _model = State(initialValue: ShareModel(song)) }

    var body: some View {
        NavigationStack {
            ShareSheetLayout(hasLyrics: !model.lines.isEmpty, showsLines: model.subject == .lyrics) {
                PicturePreview(card: model.card, picture: picture.map(shared))
            } subject: {
                ShareSubjectPicker(model: model)
            } lines: {
                ShareLines(model: model)
            }
            #if os(iOS)
            // The one of a list. The sheet's own takes on a color of what lies below it.
            .background(Color(.systemGroupedBackground))
            #endif
            .navigationTitle("Share")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", role: .cancel) { dismiss() }
                        .inBar()
                }
                #if os(macOS)
                ToolbarItem {
                    Button("Copy Picture") { picture.map(shared)?.copy() }
                        .disabled(picture == nil)
                }
                #endif
                ToolbarItem(placement: .confirmationAction) {
                    // Its symbol stays white in the dark appearance, unlike the text of other buttons.
                    shareButton.filledByCover(otherwise: nil)
                }
            }
        }
        .environment(\.roomForMascot, .none)
        #if os(macOS)
        .frame(width: 460, height: 640)
        #endif
        .showsNotices()
        // The window cannot ask while it shows this sheet.
        .signsInAgain()
        .task { await findLook() }
        .task(id: account.version) { await model.loadLyrics(from: account) }
        .task(id: Drawing(card: model.card, hasLook: look != nil)) { draw() }
    }

    @ViewBuilder private var shareButton: some View {
        if let picture {
            ShareLink(
                item: shared(picture),
                preview: SharePreview(model.entry.title, image: Image(decorative: picture, scale: 1))
            )
        } else {
            Button("Share", systemImage: "square.and.arrow.up") {}
                .disabled(true)
        }
    }

    private func shared(_ picture: CGImage) -> SharedPicture { SharedPicture(image: picture, title: model.entry.title) }

    private func findLook() async {
        let cover = model.entry.coverArt
        guard !cover.isEmpty else { return look = Look(cover: nil, palette: .player(nil)) }
        let image = await covers.load(cover, pixels: 1024, from: account.session)
        let seeds = await account.seeds(of: cover, in: covers)
        if !Task.isCancelled { look = Look(cover: image, palette: .player(seeds)) }
    }

    private func draw() {
        guard let look, let card = model.card else { return }
        picture = ShareCardView(card: card, cover: look.cover, palette: look.palette).picture()
    }
}
