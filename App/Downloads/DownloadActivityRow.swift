import RainyScreens
import SwiftUI

/// How far everything is that is on its way, or why nothing moves. It takes no room when there is nothing to say.
struct DownloadActivityRow: View {
    @Environment(Account.self) private var account

    var body: some View {
        if let activity = account.downloadActivity {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: activity.progress) {
                    Text(activity.pause == nil ? "Downloading" : "Downloads are waiting")
                        .font(.headline)
                }
                Text("\(activity.remaining) songs left")
                    .monospacedDigit()
                if let pause = activity.pause { WarningText(pause.text) }
                if activity.canRetry {
                    Button("Try Again") { account.retryDownloads() }
                        .buttonStyle(.bordered)
                }
            }
            .font(.subheadline)
            .padding(.vertical, 8)
            .listRowSeparator(.hidden)
        }
    }
}
