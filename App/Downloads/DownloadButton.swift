import RainyScreens
import SwiftUI

/// Downloads what is on the page. While it comes, it shows how far that is and stops it, and in the end it removes it.
struct DownloadButton: View {
    let item: DownloadItem
    @Environment(Account.self) private var account
    @Environment(Navigator.self) private var navigator

    var body: some View {
        if let control = account.downloadControl(for: item), let action = control.action {
            Button { navigator.perform(action, on: item, for: account) } label: { symbol(for: control) }
            .help(Text(action.title))
            .accessibilityLabel(Text(action.title))
            .accessibilityValue(value(for: control.status))
            .inBar()
        }
    }

    /// No `Label`: of that, a bar on iOS takes nothing but the image, and leaves the ring out.
    @ViewBuilder
    private func symbol(for control: DownloadControl) -> some View {
        switch control.status {
        case .absent: Image(systemName: "arrow.down.circle")
        case .running: ring { Image(systemName: "stop.fill") }
        // Without the permission to go on, all that is left is to remove it.
        case .stopped: ring { Image(systemName: control.action == .remove ? "xmark" : "arrow.down") }
        case .finished: Image(systemName: "arrow.down.circle.fill")
        }
    }

    private func ring(@ViewBuilder symbol: () -> some View) -> some View {
        ProgressRing(progress: account.downloadProgress(of: item), width: 2.5)
            .frame(width: 22, height: 22)
            .overlay { symbol().font(.system(size: 9, weight: .heavy)) }
    }

    private func value(for status: DownloadControl.Status) -> Text {
        switch status {
        case .absent: Text(verbatim: "")
        case .running: Text(account.downloadProgress(of: item), format: .percent.precision(.fractionLength(0)))
        case .stopped: Text("Stopped")
        case .finished: Text("Downloaded")
        }
    }
}
