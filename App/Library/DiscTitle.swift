import RainyScreens
import SwiftUI

struct DiscTitle: View {
    let disc: Disc

    var body: some View {
        HStack {
            Text("Disc \(disc.number)")
            if !disc.subtitle.isEmpty {
                Text(disc.subtitle).foregroundStyle(.secondary)
            }
        }
        .font(.headline)
    }
}
