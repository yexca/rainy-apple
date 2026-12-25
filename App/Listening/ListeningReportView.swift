import RainyScreens
import SwiftUI

struct ListeningReportView: View {
    let model: ListeningModel

    var body: some View {
        LoadedView(loader: model.report) { overview in
            if overview.isEmpty {
                NoPlays(model: model)
                    .outdated(model.isOutdated)
            } else {
                ScrollView {
                    ListeningReportContent(model: model, overview: overview)
                        .padding(.vertical)
                        .outdated(model.isOutdated)
                    CompanionRoom()
                }
            }
        } placeholder: {
            ReportPlaceholder()
        }
    }
}

private struct ListeningReportContent: View {
    let model: ListeningModel
    let overview: ListeningOverview
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var textSize

    private var areListsSideBySide: Bool { width != .compact && !textSize.isAccessibilitySize }

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            if let kind = overview.period.recapKind {
                ListeningRecap(overview: overview, kind: kind)
                    .pageMargins(.horizontal)
            }
            StatTiles(overview: overview)
                .pageMargins(.horizontal)
            TimelineSection(model: model, overview: overview)
                .pageMargins(.horizontal)
            if !overview.report.topArtists.isEmpty {
                TopShelf(title: "Top Artists", entries: overview.report.topArtists, kind: .artists)
            }
            if !overview.report.topAlbums.isEmpty {
                TopShelf(title: "Top Albums", entries: overview.report.topAlbums, kind: .albums)
            }
            TopSongs(overview: overview)
                .pageMargins(.horizontal)
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("When You Listen")
                ClockGrid(clock: overview.clock)
            }
            .pageMargins(.horizontal)
            let layout = areListsSideBySide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 32))
            layout {
                if !overview.report.topGenres.isEmpty {
                    BarList(title: "Top Genres", entries: overview.report.topGenres)
                }
                if !overview.report.clients.isEmpty {
                    BarList(title: "Players", entries: overview.report.clients, unnamed: "Unknown Player")
                }
            }
            .pageMargins(.horizontal)
        }
    }
}

/// The shape of a report on its way.
private struct ReportPlaceholder: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                TileGrid {
                    ForEach(0..<8, id: \.self) { _ in RoundedRectangle(cornerRadius: 14).frame(height: 88) }
                }
                RoundedRectangle(cornerRadius: 14).frame(height: 220)
            }
            .pageMargins()
        }
        .foregroundStyle(.fill.tertiary)
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
        .appearsLate()
    }
}
