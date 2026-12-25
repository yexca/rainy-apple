import RainyKit
import RainyModel
import RainyScreens
import SwiftUI

/// An album, a show, or a list that is downloaded as a whole, and how that stands.
struct DownloadedCollectionRow: View {
    let collection: CollectionDownload
    @Environment(Account.self) private var account
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .body) private var coverWidth = 52
    @ScaledMetric(relativeTo: .body) private var ringWidth = 20

    private var item: DownloadItem { collection.item }

    var body: some View {
        NavigationLink(value: collection.page) {
            HStack(spacing: 12) {
                cover
                    .frame(width: min(coverWidth, 80))
                VStack(alignment: .leading, spacing: 2) {
                    title
                        .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                    Group {
                        subtitle
                            .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                        if collection.isGone { WarningText("Not on the server") }
                        ForEach(collection.problems, id: \.reason) { problem in
                            Text(problem.reason.text(count: problem.count))
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if collection.state == .running {
                    ProgressRing(progress: account.downloadProgress(of: item), width: 2.5)
                        .foregroundStyle(.tint)
                        .frame(width: min(ringWidth, 40), height: min(ringWidth, 40))
                        .accessibilityHidden(true)
                }
            }
        }
        .contextMenu { DownloadActions(item: item) }
        .swipeActions(edge: .trailing) {
            ForEach(account.downloadControl(for: item)?.actions ?? [], id: \.self) { action in
                Button(String(localized: action.title), systemImage: action.symbol) {
                    navigator.perform(action, on: item, for: account)
                }
                // Not by its role: the list would take the row away before the listener has answered.
                .tint(action == .remove ? .red : nil)
            }
        }
    }

    private var cover: some View {
        switch item {
        case .album(let album):
            CoverView(
                cover: album.coverArt, width: 52, symbol: album.program ? "mic" : "square.stack",
                placeholder: album.placeholder
            )
        case .playlist(let playlist):
            CoverView(cover: playlist.coverArt, width: 52, symbol: "music.note.list", placeholder: .playlist)
        case .favorites, .song: CoverView(cover: "", width: 52, symbol: "star.fill", placeholder: .playlist)
        }
    }

    private var title: Text {
        switch item {
        case .album(let album): Text(verbatim: album.name)
        case .playlist(let playlist): Text(verbatim: playlist.name)
        case .favorites, .song: Text("Favorites")
        }
    }

    /// What it is, and how much of it is here.
    private var subtitle: some View {
        let kind = switch item {
        case .album(let album): album.program ? Text("Program") : Text("Album")
        case .playlist: Text("Playlist")
        case .favorites, .song: Text("Songs with a star")
        }
        let count = switch collection.state {
        case .finished: Text("\(collection.finishedCount) songs")
        case .running, .stopped:
            collection.songCount == 0
                ? Text("Waiting") : Text("\(collection.finishedCount) of \(collection.songCount) songs")
        }
        return collection.state == .stopped
            ? Text("\(kind) · Stopped, \(count)") : Text("\(kind) · \(count)")
    }
}
