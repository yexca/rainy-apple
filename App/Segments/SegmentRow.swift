import RainyModel
import RainyScreens
import SwiftUI

/// A song inside a file. Tapping it plays the file's songs from here, and pauses it when it plays.
struct SegmentRow: View {
    let segment: TrackSegment
    let model: SegmentsModel
    @Environment(Account.self) private var account
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var numberWidth = 28

    private var isCurrent: Bool { model.isCurrent(segment, in: account.player) }
    /// The one the player is at can always be paused.
    private var canPlay: Bool { account.canPlay(model.track) || isCurrent }
    private var artist: String { segment.artist.isEmpty ? model.track.artist : segment.artist }
    private var length: TimeInterval { segment.end - segment.start }

    var body: some View {
        Button { model.toggle(segment, with: account) } label: {
            HStack(spacing: 12) {
                Group {
                    if isCurrent {
                        PlayingSymbol(isPlaying: account.player.isPlaying)
                            .foregroundStyle(.tint)
                    } else {
                        Text(segment.position, format: .number)
                            .monospacedDigit()
                            .foregroundStyle(.quiet)
                    }
                }
                .frame(width: min(numberWidth, 56))
                VStack(alignment: .leading, spacing: 2) {
                    title
                        .font(.body)
                        .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    byline
                        .foregroundStyle(.quiet)
                }
                .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if length > 0 {
                    Text(length.clockText)
                        .monospacedDigit()
                        .foregroundStyle(.quiet)
                        .accessibilityLabel(length.spokenText)
                }
            }
            .font(.subheadline)
            .frame(minHeight: 40)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!canPlay)
        .opacity(canPlay ? 1 : 0.4)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .listRowInsets(.vertical, 6)
    }

    @ViewBuilder private var byline: some View {
        let start = Text(segment.start.clockText)
            .monospacedDigit()
            .accessibilityLabel("Starts at \(segment.start.spokenText)")
        if artist.isEmpty {
            start
        } else if textSize.isAccessibilitySize {
            Text(artist)
            start
        } else {
            HStack(spacing: 6) {
                Text(artist)
                Text(verbatim: "·").accessibilityHidden(true)
                start.layoutPriority(1)
            }
        }
    }

    private var title: Text { segment.title.isEmpty ? Text("Song \(segment.position)") : Text(segment.title) }
}
