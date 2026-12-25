import Observation
import RainyKit
import RainyModel

/// The question whether to remove a download.
@MainActor @Observable
public final class DownloadRemoval {
    public var isAsking = false
    /// What the question is about. It stays when the question closes, which still shows the name meanwhile.
    public private(set) var item: DownloadItem?

    func ask(about item: DownloadItem) {
        self.item = item
        isAsking = true
    }
}

extension Navigator {
    /// Does what a button or a menu offers. Before an album or a list is removed, the window asks.
    public func perform(_ action: DownloadAction, on item: DownloadItem, for account: Account) {
        if action == .remove { downloadRemoval.ask(about: item) } else { account.perform(action, on: item) }
    }

    /// The listener said yes.
    public func removeDownload(from account: Account) {
        guard let item = downloadRemoval.item else { return }
        account.perform(.remove, on: item)
        // Nothing is left to show on it.
        close(.download(item.target))
    }
}
