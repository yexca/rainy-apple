import RainyAPI
import SwiftUI

/// Where the password goes, and whether anybody on the way could read it.
struct ServerLabel: View {
    let address: ServerAddress

    var body: some View {
        Label {
            Text(address.url.absoluteString)
                .lineLimit(2)
        } icon: {
            Image(systemName: address.isEncrypted ? "lock.fill" : "lock.open")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(address.isEncrypted ? "Encrypted connection" : "Connection without encryption")
        .accessibilityValue(address.url.absoluteString)
    }
}
