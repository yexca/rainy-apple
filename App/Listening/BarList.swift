import RainyModel
import SwiftUI

/// Entries with their plays, and a bar for each.
struct BarList: View {
    let title: LocalizedStringResource
    let entries: [ListeningReport.TopEntry]
    /// For an entry without a name.
    var unnamed: LocalizedStringResource?

    var body: some View {
        let most = max(1, entries.map(\.plays).max() ?? 1)
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title)
            ForEach(entries.indices, id: \.self) { index in
                let entry = entries[index]
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Group {
                            if entry.name.isEmpty, let unnamed { Text(unnamed) } else { Text(verbatim: entry.name) }
                        }
                        Spacer(minLength: 0)
                        Text("\(entry.plays) plays")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    Capsule()
                        .fill(.fill.tertiary)
                        .frame(height: 6)
                        .overlay(alignment: .leading) {
                            GeometryReader { space in
                                Capsule()
                                    .fill(.tint)
                                    .frame(width: max(6, space.size.width * Double(entry.plays) / Double(most)))
                            }
                        }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
