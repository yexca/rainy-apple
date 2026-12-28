import RainyModel
import RainyScreens
import SwiftUI

/// The content of a show's page.
struct ShowEpisodes: View {
    let model: AlbumModel
    let album: Album
    let show: Show
    @Environment(Account.self) private var account

    var body: some View {
        PageList {
            header
                .listRowSeparator(.hidden)
            if show.hasSeveralYears {
                ForEach(show.years) { year in
                    PageSection { rows(of: year.episodes) } title: { title(of: year) }
                }
            } else if show.isDated {
                rows(of: show.episodes)
            } else {
                DiscSections(tracks: show.episodes, row: row)
            }
            CompanionRoom()
        }
        .glowsAtTheTop(of: album.coverArt)
        .task(id: model.progressVersion(for: account)) { await model.loadProgress(from: account) }
    }

    private var header: some View {
        CollectionHeader(cover: album.coverArt, symbol: "mic", title: album.name) {
            AlbumArtists(album: album)
                .font(.title3)
            HStack(spacing: 6) {
                if let years {
                    Text(verbatim: years)
                    Text(verbatim: "·").accessibilityHidden(true)
                }
                SongCount(count: show.episodes.count, duration: album.duration, areEpisodes: true)
            }
            .font(.subheadline)
            .foregroundStyle(.quiet)
        } buttons: {
            PlayButton(title: model.isStarted(for: account) ? "Continue" : "Play") { model.continueShow(with: account) }
                .controlSize(.large)
                .disabled(!model.canContinue || !account.canPlay(show.episodes))
        }
        .padding(.vertical, 8)
        .environment(\.placeholderArt, album.placeholder)
    }

    private var years: String? {
        if show.hasSeveralYears, let span = show.span { return "\(span.lowerBound)–\(span.upperBound)" }
        return album.year > 0 ? String(album.year) : nil
    }

    private func title(of year: Show.Year) -> some View {
        Group {
            if let number = year.number { Text(verbatim: String(number)) } else { Text("No Date") }
        }
        .font(.headline)
        .foregroundStyle(.sectionTitle)
    }

    private func rows(of episodes: [Track]) -> some View { ForEach(episodes, content: row) }

    private func row(_ episode: Track) -> some View {
        SongRow(
            track: episode, lead: show.isDated ? .date(show.date(of: episode)) : .number(episode.trackNumber),
            page: .album(album.id), artist: album.artist, progress: model.progress(of: episode, for: account)
        ) {
            account.play(show.episodes, from: show.episodes.firstIndex { $0.id == episode.id })
        }
    }
}
