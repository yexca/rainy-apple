import RainyModel
import SwiftUI

/// Tells how many songs are inside a file and leads to them.
struct SegmentsButton: View {
    let track: Track
    @Environment(SegmentsRequest.self) private var request

    #if os(iOS)
    private static let height = 44.0
    #else
    private static let height = 28.0
    #endif

    var body: some View {
        Button { request.track = track } label: {
            Text("\(track.segmentCount) songs")
                .font(.caption.weight(.medium))
                .foregroundStyle(.tint)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.fill.tertiary, in: .capsule)
                .frame(minHeight: Self.height)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel("Show the \(track.segmentCount) songs in this file")
    }
}
