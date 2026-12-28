import RainyModel
import RainyPlayer
import SwiftUI

/// The file of a song, and what the server makes of it.
struct SoundDetails: View {
    let track: Track
    let conversion: Transcode?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            row("File", track.soundText)
            if let conversion {
                row("Playing As", conversion.soundText)
                Text("""
                The server converts this song because of the quality in Settings, or because this device can’t play \
                the file.
                """)
                .font(.footnote)
                .foregroundStyle(.quiet)
            }
        }
        // Not those of the small gray line that opens it. `.primary` alone would be a shade of its gray.
        .font(.subheadline)
        .foregroundStyle(Color.primary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(idealWidth: 280, maxWidth: 320, alignment: .leading)
        .padding()
    }

    private func row(_ title: LocalizedStringResource, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.quiet)
            Text(verbatim: value)
        }
        .accessibilityElement(children: .combine)
    }
}
