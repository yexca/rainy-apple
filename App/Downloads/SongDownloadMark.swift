import RainyModel
import RainyScreens
import SwiftUI

/// Whether a song is on this device. It is a view of its own, so that a download on its way only draws this again.
struct SongDownloadMark: View {
    let track: Track.ID
    @Environment(Account.self) private var account
    @ScaledMetric(relativeTo: .subheadline) private var size = 13

    var body: some View {
        switch account.downloadMark(of: track) {
        case .here?:
            Image(systemName: "arrow.down.circle.fill")
                .imageScale(.small)
                .foregroundStyle(.quiet)
                .accessibilityLabel("Downloaded")
        case .coming(let progress)?:
            ProgressRing(progress: progress)
                .foregroundStyle(.quiet)
                .frame(width: size, height: size)
                .accessibilityElement()
                .accessibilityLabel(
                    "Downloading, \(progress.formatted(.percent.precision(.fractionLength(0))))"
                )
        case nil: EmptyView()
        }
    }
}
