import RainyScreens
import SwiftUI

/// The picture as it will be sent.
struct PicturePreview: View {
    let card: ShareCard?
    let picture: SharedPicture?

    var body: some View {
        if let card, let picture {
            Image(decorative: picture.image, scale: 1)
                .resizable()
                .scaledToFit()
                .clipShape(.rect(cornerRadius: 16))
                .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
                .draggable(picture)
                .accessibilityElement()
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel(Text(verbatim: spokenText(of: card)))
        } else {
            ProgressView()
        }
    }

    private func spokenText(of card: ShareCard) -> String {
        ([card.title, card.artist] + card.lines.flatMap { [$0.text] + $0.translations })
            .filter { !$0.isEmpty }
            .formatted(.list(type: .and, width: .narrow))
    }
}
