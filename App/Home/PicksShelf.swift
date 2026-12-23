import RainyModel
import RainyScreens
import SwiftUI

/// Songs picked for the listener, one kind at a time.
struct PicksShelf: View {
    let model: HomeModel
    @Environment(Account.self) private var account
    @Environment(\.horizontalSizeClass) private var width
    @ScaledMetric(relativeTo: .subheadline) private var columnWidth = 310

    private static let rows = 4

    var body: some View {
        if let kind = model.pickKind, let tracks = model.picks.value?.tracks(kind) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: model.pickKinds.count > 1 ? "Picked for You" : kind.title) {
                        if kind.isRandom {
                            RefreshButton(title: "Show Other Songs") { await model.pickOthers(at: .now, from: account) }
                        }
                    }
                    if model.pickKinds.count > 1 { PickKindPicker(model: model) }
                }
                .pageMargins(.horizontal)
                shelf(of: tracks, kind: kind)
                    // Another kind starts at its first song.
                    .id(kind)
            }
        }
    }

    private func shelf(of tracks: [Track], kind: PickKind) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 20) {
                ForEach(Array(stride(from: 0, to: tracks.count, by: Self.rows)), id: \.self) { start in
                    VStack(spacing: 0) {
                        ForEach(tracks[start..<min(start + Self.rows, tracks.count)]) { track in
                            PickRow(track: track, reason: kind == .tryNew ? model.reason(for: track) : nil) {
                                account.play(tracks, from: tracks.firstIndex { $0.id == track.id })
                            }
                        }
                    }
                    // Large text asks for more than a phone has.
                    .containerRelativeFrame(.horizontal) { width, _ in min(columnWidth, 480, width) }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, width.pageMargin, for: .scrollContent)
    }
}
