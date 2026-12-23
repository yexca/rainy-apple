import RainyScreens
import SwiftUI

/// The colors of the cover, dark enough for white text on any of them.
struct CoverBackground: View {
    let cover: String
    @Environment(Account.self) private var account
    @Environment(CoverStore.self) private var covers
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Color.black
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .blur(radius: 70, opaque: true)
                    .saturation(1.3)
                    .transition(.opacity)
                    .id(cover)
            } else {
                Rectangle().fill(Color.accentColor.gradient)
            }
            Color.black.opacity(0.62)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task(id: cover) {
            let new = cover.isEmpty ? nil : await covers.load(cover, pixels: 128, from: account.session.client)
            if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.6)) { image = new } }
        }
    }
}
