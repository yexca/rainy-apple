import RainyModel
import SwiftUI

/// The start of a song's row: its cover or number, or that it plays.
struct SongLead: View {
    let track: Track
    let lead: SongRow.Lead
    let isCurrent: Bool
    let isPlaying: Bool

    @ScaledMetric(relativeTo: .subheadline) private var coverWidth = 44
    @ScaledMetric(relativeTo: .subheadline) private var numberWidth = 28

    var body: some View {
        switch lead {
        case .cover:
            CoverView(cover: track.coverArt, width: 44, cornerRadius: 6)
                .overlay {
                    if isCurrent {
                        RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.45))
                        PlayingSymbol(isPlaying: isPlaying)
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: min(coverWidth, 72))
        case .number(let number):
            Group {
                if isCurrent {
                    PlayingSymbol(isPlaying: isPlaying)
                        .foregroundStyle(.tint)
                } else if number > 0 {
                    Text(number, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .frame(width: min(numberWidth, 56))
        }
    }
}
