import RainyScreens
import SwiftUI

/// The month before on the home page. It opens the listening report of that month.
struct RecapCard: View {
    let recap: MonthRecap
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var width = MixCard.width

    var body: some View {
        NavigationLink(value: Destination.recap(recap.month)) {
            VStack(alignment: .leading, spacing: 8) {
                RecapArt(days: recap.days)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Monthly Recap")
                        .font(.headline)
                    Text("\(recap.month.date.monthText(withYear: false)) · \(recap.duration.lengthText)")
                    if let artist = recap.artist {
                        Text("Most played: \(artist)")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
                .lineLimit(textSize.isAccessibilitySize ? 4 : 2)
                .multilineTextAlignment(.leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(width: min(width, MixCard.maximum))
    }
}

/// The plays of each day as a picture.
private struct RecapArt: View {
    let days: [Int]

    private static let colors = [
        Color(red: 0.12, green: 0.44, blue: 0.92), Color(red: 0.05, green: 0.15, blue: 0.38),
    ]

    var body: some View {
        let most = max(1, days.max() ?? 1)
        Rectangle()
            .fill(LinearGradient(colors: Self.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { space in
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(days.indices, id: \.self) { day in
                            Capsule()
                                // A day without music is still a day.
                                .frame(height: max(3, space.size.height * 0.62 * Double(days[day]) / Double(most)))
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(20)
            }
            .clipShape(.rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.primary.opacity(0.08))
            }
            .accessibilityHidden(true)
    }
}
