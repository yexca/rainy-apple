import RainyModel
import RainyScreens
import SwiftUI

/// Every play of a period, the latest one first.
struct HistoryView: View {
    let model: ListeningModel

    var body: some View {
        let list = model.history
        PagedView(list: list) {
            PageList {
                if let total = list.total {
                    Text("\(total) plays in this period")
                        .font(.subheadline)
                        .foregroundStyle(.quiet)
                        .listRowSeparator(.hidden)
                        .listRowInsets(.vertical, 0)
                }
                ForEach(model.historyDays) { day in
                    PageSection {
                        ForEach(day.plays) { play in
                            HistoryRow(play: play)
                                .onAppear { Task { await list.appeared(play) } }
                        }
                    } title: {
                        Text(title(of: day.day))
                            .font(.headline)
                            .foregroundStyle(.sectionTitle)
                    }
                }
                PagedFooter(list: list)
                    .listRowSeparator(.hidden)
                CompanionRoom()
            }
            .outdated(model.isOutdated)
            // Another list starts at its top.
            .id(list.query)
        } placeholder: {
            RowsPlaceholder()
        } empty: {
            NoPlays(model: model)
                .outdated(model.isOutdated)
        }
    }

    /// `Today`, `Yesterday`, or `Friday, October 2`, with the year where it is another one.
    private func title(of day: PartialDate) -> String {
        switch model.age(of: day) {
        case 0: return String(localized: "Today")
        case 1: return String(localized: "Yesterday")
        default:
            let style = Date.FormatStyle(timeZone: .gmt).weekday(.wide).month(.wide).day()
            return day.start.formatted(day.year == model.today?.day.year ? style : style.year())
        }
    }
}

private struct HistoryRow: View {
    let play: Play
    @Environment(Account.self) private var account
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        PlayedSongRow(
            track: account.songToPlay(play.track), title: play.title, artist: artistAndAlbum,
            placeholder: play.placeholder
        ) {
            VStack(alignment: textSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                if let time = play.playedAt { Text(time, format: .dateTime.hour().minute()) }
                if !play.client.isEmpty {
                    Text(verbatim: play.client)
                        .font(.caption)
                        .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
                }
            }
        } play: {
            // The list is not something to listen to in this order.
            if let track = account.songToPlay(play.track) { account.play([track]) }
        }
        .listRowInsets(.vertical, 2)
    }

    private var artistAndAlbum: String {
        guard !play.artist.isEmpty, !play.album.isEmpty else { return play.artist + play.album }
        return String(localized: "\(play.artist) · \(play.album)")
    }
}
