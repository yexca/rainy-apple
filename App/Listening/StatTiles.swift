import RainyScreens
import SwiftUI

/// The numbers of a period.
struct StatTiles: View {
    let overview: ListeningOverview
    /// Larger text needs wider boxes.
    @ScaledMetric(relativeTo: .title2) private var minimum = 145

    var body: some View {
        let (totals, report, change) = (overview.totals, overview.report, overview.change)
        TileGrid(minimum: minimum) {
            StatTile(title: "Plays", value: totals.plays.formatted()) { change.plays.map(ChangeLabel.init) }
            StatTile(title: "Listening Time", value: totals.duration.lengthText) {
                change.duration.map(ChangeLabel.init)
            }
            StatTile(title: "Artists", value: totals.artists.formatted()) { new(report.newArtists) }
            StatTile(title: "Songs", value: totals.tracks.formatted()) { new(report.newTracks) }
            StatTile(title: "Albums", value: totals.albums.formatted()) { EmptyView() }
            StatTile(title: "Days with Music", value: report.activeDays.formatted()) {
                Text("Longest streak: \(report.longestStreak) days")
            }
            StatTile(title: "Plays per Day", value: playsPerDay) { EmptyView() }
            if let first = report.firstPlayAt {
                StatTile(title: "Listening Since", value: first.formatted(date: .abbreviated, time: .omitted)) {
                    EmptyView()
                }
            }
        }
    }

    @ViewBuilder
    private func new(_ count: Int) -> some View {
        if count > 0 { Text("\(count) new") }
    }

    /// Few plays a day are told apart by a fraction.
    private var playsPerDay: String {
        let value = overview.playsPerDay
        return value.formatted(.number.precision(.fractionLength(value < 10 ? 0...1 : 0...0)))
    }
}

private struct StatTile<Detail: View>: View {
    let title: LocalizedStringResource
    let value: String
    @ViewBuilder let detail: Detail
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.6)
            detail
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.fill.quaternary, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

/// How the time before was: `↑ 12% vs. the period before`.
private struct ChangeLabel: View {
    let change: Double

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if change != 0 {
                Image(systemName: change > 0 ? "arrow.up" : "arrow.down")
                    .imageScale(.small)
                    .accessibilityLabel(change > 0 ? "up" : "down")
            }
            Text("\(abs(change).formatted(.percent)) vs. the period before")
        }
    }
}
