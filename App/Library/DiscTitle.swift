import RainyScreens
import SwiftUI

struct DiscTitle: View {
    let disc: Disc

    var body: some View {
        HStack {
            Text("Disc \(disc.number)")
                .foregroundStyle(.sectionTitle)
            if !disc.subtitle.isEmpty {
                Text(disc.subtitle).foregroundStyle(.quiet)
            }
        }
        .font(.headline)
    }
}
