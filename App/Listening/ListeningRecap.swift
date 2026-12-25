import RainyModel
import RainyScreens
import SwiftUI

enum RecapKind { case month, year }

extension ListeningPeriod {
    /// Only a month or a year of the calendar is looked back at.
    var recapKind: RecapKind? {
        switch self {
        case .month: .month
        case .year: .year
        case .days, .months, .allTime: nil
        }
    }
}

/// What a month or a year was like, above its numbers.
struct ListeningRecap: View {
    let overview: ListeningOverview
    @Environment(Account.self) private var account
    let kind: RecapKind
    @ScaledMetric(relativeTo: .body) private var minimum = 220

    private var report: ListeningReport { overview.report }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(overview.period.title) Recap")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.tint)
                Text("You listened for \(overview.totals.duration.lengthText)")
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.quiet)
            }
            TileGrid(columns: [3, 2, 1], minimum: minimum) { facts }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(.tint)
                .mask(LinearGradient(
                    colors: [.black.opacity(0.18), .black.opacity(0.05)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
        }
    }

    /// `120 plays · 45 songs · 12 artists`.
    private var summary: String {
        let (plays, songs, artists) = (overview.totals.plays, overview.totals.tracks, overview.totals.artists)
        let parts = [
            String(localized: "\(plays) plays"), String(localized: "\(songs) songs"),
            String(localized: "\(artists) artists"),
        ]
        return parts.dropFirst().reduce(parts[0]) { String(localized: "\($0) · \($1)") }
    }

    @ViewBuilder
    private var facts: some View {
        if let artist = report.topArtists.first {
            RecapFact(
                title: "Top Artist", value: artist.name, detail: String(localized: "\(artist.plays) plays"),
                page: artist.available ? .artist(Artist.ID(artist.id)) : nil
            ) {
                CoverView(
                    cover: artist.coverArt, width: 44, cornerRadius: 100, symbol: "music.microphone",
                    placeholder: .artist
                )
            }
        }
        if let song = report.topTracks.first {
            let plays = String(localized: "\(song.plays) plays")
            RecapFact(
                title: "Top Song", value: song.name.isEmpty ? String(localized: "Unknown Song") : song.name,
                detail: song.artist.isEmpty ? plays : String(localized: "\(song.artist) · \(plays)"),
                page: account.songToPlay(song.track)?.albumId.map(Destination.album)
            ) {
                CoverView(cover: song.coverArt, width: 44, cornerRadius: 6, placeholder: song.placeholder)
            }
        }
        RecapFact(
            title: "New to You", value: String(localized: "\(report.newArtists) new artists"),
            detail: String(localized: "\(report.newTracks) new songs")
        ) { FactSymbol(name: "sparkles") }
        if let habit = overview.clock.habit {
            RecapFact(
                title: "You Listen Most On", value: habit.weekdayText,
                detail: String(localized: "usually around \(habit.hourText)")
            ) { FactSymbol(name: "clock") }
        }
        RecapFact(
            title: "Longest Streak", value: String(localized: "\(report.longestStreak) days in a row"),
            detail: String(localized: "music on \(report.activeDays) days")
        ) { FactSymbol(name: "flame") }
        if let change = overview.change.duration {
            RecapFact(
                title: kind == .month ? "Compared with the Month Before" : "Compared with the Year Before",
                value: text(for: change), detail: String(localized: "listening time")
            ) { FactSymbol(name: change < 0 ? "chart.line.downtrend.xyaxis" : "chart.line.uptrend.xyaxis") }
        } else if let first = report.firstPlayAt {
            RecapFact(
                title: "Listening Since", value: first.formatted(date: .abbreviated, time: .omitted),
                detail: String(localized: "your first play in Rainy")
            ) { FactSymbol(name: "calendar") }
        }
    }

    private func text(for change: Double) -> String {
        let percent = abs(change).formatted(.percent)
        return switch change {
        case 0: String(localized: "About the same")
        case ..<0: String(localized: "\(percent) less")
        default: String(localized: "\(percent) more")
        }
    }
}

private struct FactSymbol: View {
    let name: String

    var body: some View {
        Circle()
            .fill(.tint.opacity(0.15))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                Image(systemName: name)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(0.45)
                    .foregroundStyle(.tint)
            }
            .accessibilityHidden(true)
    }
}

private struct RecapFact<Picture: View>: View {
    let title: LocalizedStringResource
    let value: String
    let detail: String
    /// Where it leads to, if anywhere.
    var page: Destination?
    @ViewBuilder let picture: Picture
    @ScaledMetric(relativeTo: .body) private var pictureWidth = 44

    var body: some View {
        if let page {
            NavigationLink(value: page) { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            picture
                .frame(width: min(pictureWidth, 72))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.quiet)
                Text(value)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.quiet)
                    .lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if page != nil {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity)
        .background(.background.opacity(0.6), in: .rect(cornerRadius: 12))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
