import RainyScreens
import SwiftUI

struct DownloadSettingsSection: View {
    @Bindable var app: AppModel
    let account: Account
    @State private var isAsking = false
    /// Found out when the listener asks: it looks at every song.
    @State private var loss = DownloadLoss.nothing

    private var offersDownloads: Bool { account.downloadObstacle?.isFinal != true }

    var body: some View {
        Section {
            if let obstacle = account.downloadObstacle {
                Text(obstacle.text)
                    .font(.subheadline)
                    .foregroundStyle(.quiet)
            }
            if offersDownloads || account.hasSomeDownloads {
                LabeledContent(
                    "Storage Used",
                    value: account.downloadedByteCount.formatted(.byteCount(style: .file, spellsOutZero: false))
                )
            }
            if offersDownloads {
                Toggle(isOn: $app.downloads.usesCellular) {
                    Text(networks)
                    // The system makes it gray by itself, like the title of a section.
                    Text(explanation)
                        .foregroundStyle(.sectionTitle)
                }
            }
            if account.hasSomeDownloads { removeButton }
        } header: {
            Text("Downloads")
                .foregroundStyle(.sectionTitle)
        }
    }

    private var removeButton: some View {
        Button("Remove All Downloads", role: .destructive) {
            loss = account.lossWithDownloads
            isAsking = true
        }
        .confirmationDialog("Remove all downloads?", isPresented: $isAsking, titleVisibility: .visible) {
            Button("Remove All Downloads", role: .destructive) { account.removeAllDownloads() }
        } message: {
            Text(loss.text)
        }
    }

    // A Mac has no cellular network of its own, but it can be on the hotspot of a phone.
    #if os(macOS)
    private let networks: LocalizedStringResource = "Download over Personal Hotspots"
    private let explanation: LocalizedStringResource = """
    Also allows networks in Low Data Mode. Without this, downloads wait for another network. Playing music doesn’t \
    depend on it.
    """
    #else
    private let networks: LocalizedStringResource = "Download over Cellular"
    private let explanation: LocalizedStringResource = """
    Also allows personal hotspots and networks in Low Data Mode. Without this, downloads wait for Wi-Fi. Playing \
    music doesn’t depend on it.
    """
    #endif
}
