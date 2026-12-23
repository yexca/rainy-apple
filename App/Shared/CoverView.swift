import RainyScreens
import SwiftUI

/// A square cover, or a symbol where there is none.
struct CoverView: View {
    let cover: String
    /// About how wide it is drawn, in points. Decides which size is loaded.
    let width: CGFloat
    var cornerRadius: CGFloat = 8
    var symbol = "music.note"

    @Environment(Account.self) private var account
    @Environment(CoverStore.self) private var covers
    @Environment(\.displayScale) private var scale
    @State private var loaded: Loaded?

    private struct Loaded {
        let cover: String
        let image: CGImage
    }

    private struct Request: Hashable {
        let cover: String
        let pixels: Int
        let version: Account.Version
    }

    private var pixels: Int { [128, 256, 512, 1024].first { CGFloat($0) >= width * scale } ?? 1024 }

    private var image: CGImage? {
        guard !cover.isEmpty else { return nil }
        if let loaded, loaded.cover == cover { return loaded.image }
        return covers.image(cover, pixels: pixels)
    }

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    MissingCover(symbol: symbol)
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
        if let image, !Task.isCancelled { loaded = Loaded(cover: cover, image: image) }
    }
}
