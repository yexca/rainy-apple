import RainyModel
import RainyPlayer
import SwiftUI

/// Says in a word how good the sound is that plays, and tells more on request.
struct SoundBadge: View {
    let track: Track
    /// What the server makes of the file.
    let conversion: Transcode?
    @State private var isShowingDetails = false

    var body: some View {
        if !title.isEmpty {
            Button { isShowingDetails = true } label: {
                Text(verbatim: title)
                    .lineLimit(1)
                    // A finger needs more room than the line has.
                    .padding(12)
                    .contentShape(.rect)
                    .padding(-12)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sound Quality")
            .accessibilityValue(Text(verbatim: title))
            .popover(isPresented: $isShowingDetails) {
                SoundDetails(track: track, conversion: conversion)
                    .presentationCompactAdaptation(.popover)
                    // Its glass follows the system, not the page below, and would be light behind the light text.
                    .preferredColorScheme(.dark)
                    .onGlass()
            }
        }
    }

    private var title: String {
        if conversion != nil { return String(localized: "Converted") }
        return track.isLossless ? String(localized: "Lossless") : track.formatName
    }
}
