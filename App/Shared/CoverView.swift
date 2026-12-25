import RainyScreens
import SwiftUI

/// A square cover, or what stands in for it where there is none.
struct CoverView: View {
    let cover: String
    /// About how wide it is drawn, in points. Decides which size is loaded.
    let width: CGFloat
    var cornerRadius: CGFloat = 8
    var symbol = "music.note"
    var placeholder: PlaceholderArt?

    @Environment(Account.self) private var account
    @Environment(CoverStore.self) private var covers
    @Environment(\.displayScale) private var scale
    @Environment(\.placeholderArt) private var surroundingPlaceholder
    @State private var answer: Answer?

    private struct Answer {
        let cover: String
        /// nil when it could not be loaded.
        let image: CGImage?
    }

    private struct Request: Hashable {
        let cover: String
        let pixels: Int
        let version: Account.Version
    }

    private var pixels: Int { CoverStore.sizes.first { CGFloat($0) >= width * scale } ?? 1024 }

    private var image: CGImage? {
        guard !cover.isEmpty else { return nil }
        if let answer, answer.cover == cover, let image = answer.image { return image }
        return covers.image(cover, pixels: pixels)
    }

    private var isLoading: Bool { !covers.isMissing(cover) && answer?.cover != cover }

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    MissingCover(symbol: symbol, art: placeholder ?? surroundingPlaceholder, isLoading: isLoading)
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(.primary.opacity(0.08))
            }
            .accessibilityHidden(true)
            .task(id: Request(cover: cover, pixels: pixels, version: account.version)) { await load() }
    }

    private func load() async {
        guard image == nil, !cover.isEmpty else { return }
        let image = await covers.load(cover, pixels: pixels, from: account.session.client)
        if !Task.isCancelled { answer = Answer(cover: cover, image: image) }
    }
}
