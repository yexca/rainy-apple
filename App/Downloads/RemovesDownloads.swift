import RainyScreens
import SwiftUI

extension View {
    /// Asks before the download of an album or a list is removed.
    func removesDownloads(_ navigator: Navigator) -> some View {
        modifier(RemovesDownloads(navigator: navigator, removal: navigator.downloadRemoval))
    }
}

private struct RemovesDownloads: ViewModifier {
    let navigator: Navigator
    @Bindable var removal: DownloadRemoval
    @Environment(Account.self) private var account

    func body(content: Content) -> some View {
        content.alert(title, isPresented: $removal.isAsking, presenting: removal.item) { _ in
            Button("Remove Download", role: .destructive) { navigator.removeDownload(from: account) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            if account.isOnlyHere(item) {
                Text("Your server doesn’t have it. After this, you can’t download it again.")
            } else {
                Text("The songs stay on your server.")
            }
        }
    }

    private var title: LocalizedStringResource {
        switch removal.item {
        case .album(let album)?: "Remove the download of “\(album.name)”?"
        case .playlist(let playlist)?: "Remove the download of “\(playlist.name)”?"
        case .song(let track)?: "Remove the download of “\(track.title)”?"
        case .favorites?, nil: "Remove the download of your favorites?"
        }
    }
}
