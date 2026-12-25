import Observation
import RainyKit
import RainyModel

/// What goes with a download and could not be downloaded again, because the server does not have it.
public enum DownloadLoss: Equatable, Sendable {
    case nothing, some, everything
}

extension Account {
    public func loss(with item: DownloadItem) -> DownloadLoss {
        let downloads = session.downloads
        if downloads.collection(item.target)?.isGone == true { return .everything }
        guard downloads.hasOnlyCopies(item.target) else { return .nothing }
        return if case .song = item { .everything } else { .some }
    }
}

/// The question whether to remove a download.
@MainActor @Observable
public final class DownloadRemoval {
    public var isAsking = false
    /// What the question is about. It stays when the question closes, which still shows the name meanwhile.
    public private(set) var item: DownloadItem?
    public private(set) var loss = DownloadLoss.nothing

    func ask(about item: DownloadItem, losing loss: DownloadLoss) {
        (self.item, self.loss) = (item, loss)
        isAsking = true
    }
}

extension Navigator {
    /// Does what a button or a menu offers. Before an album or a list is removed, the window asks.
    public func perform(_ action: DownloadAction, on item: DownloadItem, for account: Account) {
        guard action == .remove else { return account.perform(action, on: item) }
        downloadRemoval.ask(about: item, losing: account.loss(with: item))
    }

    /// The listener said yes.
    public func removeDownload(from account: Account) {
        guard let item = downloadRemoval.item else { return }
        account.perform(.remove, on: item)
        // Nothing is left to show on it.
        close(.download(item.target))
    }
}
