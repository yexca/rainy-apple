import SwiftUI

struct QueueTitle: View {
    let count: Int

    var body: some View {
        VStack(alignment: .leading) {
            Text("Playing Next")
                .foregroundStyle(.sectionTitle)
            if count > 0 {
                Text("\(count) songs")
                    .font(.caption)
                    .foregroundStyle(.quiet)
            }
        }
        // One heading, not two.
        .accessibilityElement(children: .combine)
    }
}
