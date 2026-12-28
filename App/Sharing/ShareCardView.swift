import RainyScreens
import SwiftUI

/// What the picture shows. It looks the same whatever the device, its text size, and its appearance are.
struct ShareCardView: View {
    let card: ShareCard
    let cover: CGImage?
    let palette: CoverPalette

    private static let width = 360.0
    /// Pixels in a point: the picture is 1,080 pixels wide.
    private static let scale = 3.0

    var body: some View {
        Group {
            if card.lines.isEmpty { song } else { lyrics }
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.leading)
        .padding(28)
        .frame(width: Self.width, alignment: .leading)
        .background { backdrop }
        .environment(\.colorScheme, .dark)
    }

    func picture() -> CGImage? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = Self.scale
        renderer.isOpaque = true
        return renderer.cgImage
    }

    private var song: some View {
        VStack(alignment: .leading, spacing: 20) {
            picture(ofWidth: Self.width - 56, cornerRadius: 14)
            VStack(alignment: .leading, spacing: 4) {
                LyricText(text: card.title)
                    .font(.system(size: 24, weight: .bold))
                    .lineLimit(3)
                artist.font(.system(size: 17, weight: .medium))
            }
        }
    }

    private var lyrics: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 16) {
                // A line of the refrain can be there twice.
                ForEach(Array(card.lines.enumerated()), id: \.offset) { _, line in
                    VStack(alignment: .leading, spacing: 4) {
                        LyricText(text: line.text)
                            .font(.system(size: 24, weight: .bold))
                        ForEach(line.translations, id: \.self) { translation in
                            LyricText(text: translation)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Color(palette.secondary))
                        }
                    }
                }
            }
            HStack(spacing: 12) {
                picture(ofWidth: 48, cornerRadius: 8)
                VStack(alignment: .leading, spacing: 2) {
                    LyricText(text: card.title)
                        .font(.system(size: 15, weight: .semibold))
                    artist.font(.system(size: 13, weight: .medium))
                }
                .lineLimit(1)
            }
        }
    }

    @ViewBuilder private var artist: some View {
        if !card.artist.isEmpty {
            LyricText(text: card.artist)
                .foregroundStyle(Color(palette.secondary))
                .lineLimit(2)
        }
    }

    private func picture(ofWidth width: Double, cornerRadius: Double) -> some View {
        Color(palette.accent).opacity(0.25)
            .overlay {
                if let cover {
                    Image(decorative: cover, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: width * 0.36))
                        .foregroundStyle(Color(palette.accent))
                }
            }
            .frame(width: width, height: width)
            .clipShape(.rect(cornerRadius: cornerRadius))
    }

    /// Like the one of Now Playing, standing still.
    private var backdrop: some View {
        let places: [UnitPoint] = [.topLeading, .trailing, .bottomLeading]
        return ZStack {
            Color(palette.base)
            ForEach(Array(zip(palette.fields, places).enumerated()), id: \.offset) { _, field in
                EllipticalGradient(
                    colors: [Color(field.0), Color(field.0).opacity(0)], center: field.1, endRadiusFraction: 0.8
                )
            }
        }
    }
}
