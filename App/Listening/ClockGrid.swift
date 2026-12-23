import RainyScreens
import SwiftUI

/// Plays by the day of the week and the hour. An hour with more plays is darker and larger.
struct ClockGrid: View {
    let clock: ListeningClock
    @State private var selected: ListeningClock.Cell?

    private static let spacing = 2.0

    /// The first day of the week is the one the listener chose in the system's settings.
    private var weekdays: [Int] { ListeningClock.weekdays(startingOn: Calendar.current.firstWeekday) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: Self.spacing) {
                ForEach(weekdays, id: \.self) { weekday in
                    HStack(spacing: 8) {
                        name(of: weekday)
                        ClockRow(clock: clock, weekday: weekday, spacing: Self.spacing, selected: $selected)
                    }
                }
                HStack(spacing: 8) {
                    name(of: nil)
                    HStack(spacing: 0) {
                        ForEach([0, 6, 12, 18], id: \.self) { hour in
                            Text(ListeningClock.shortText(ofHour: hour))
                                .lineLimit(1)
                                .fixedSize()
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .accessibilityHidden(true)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            // The numbers are below, in the size the listener wants.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) {
                    caption
                    Spacer(minLength: 0)
                    legend
                }
                VStack(alignment: .leading, spacing: 8) {
                    caption
                    legend
                }
            }
            .font(.subheadline)
        }
        .frame(maxWidth: 720, alignment: .leading)
    }

    /// It cannot wrap, so it only grows as far as it fits.
    private var legend: some View {
        ClockLegend()
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// As wide as the longest one, so that the rows begin at the same place.
    private func name(of weekday: Int?) -> some View {
        ZStack(alignment: .leading) {
            ForEach(weekdays, id: \.self) { Text(ListeningClock.name(of: $0, isShort: true)).hidden() }
            if let weekday { Text(ListeningClock.name(of: weekday, isShort: true)) }
        }
        .accessibilityHidden(true)
    }

    private var caption: some View {
        Group {
            if let selected {
                Text("\(selected.weekdayText), \(selected.hourText): \(clock[selected]) plays")
            } else if let peak = clock.peak {
                Text("Most plays: \(peak.weekdayText), \(peak.hourText)")
            }
        }
        .monospacedDigit()
        .accessibilityHidden(selected != nil)
    }
}

/// One day of the week. VoiceOver reads it as one element that goes through the hours.
private struct ClockRow: View {
    let clock: ListeningClock
    let weekday: Int
    let spacing: CGFloat
    @Binding var selected: ListeningClock.Cell?
    @State private var width = 0.0
    @State private var spokenHour: Int?

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<24, id: \.self) { hour in
                let cell = ListeningClock.Cell(weekday: weekday, hour: hour)
                ClockSquare(level: clock.level(of: cell), isSelected: selected == cell)
            }
        }
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .gesture(SpatialTapGesture().onEnded { select(at: $0.location.x) })
        .onContinuousHover { phase in
            switch phase {
            case .active(let place): select(at: place.x)
            case .ended: if selected?.weekday == weekday { selected = nil }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(ListeningClock.name(of: weekday))
        .accessibilityValue(spokenText)
        .accessibilityAdjustableAction { direction in
            let hour = spokenHour ?? clock.peakHour(on: weekday) ?? 0
            switch direction {
            case .increment: spokenHour = spokenHour == nil ? hour : min(23, hour + 1)
            case .decrement: spokenHour = spokenHour == nil ? hour : max(0, hour - 1)
            @unknown default: break
            }
        }
    }

    /// The whole day first, and an hour once the listener asks for it.
    private var spokenText: String {
        if let spokenHour {
            let plays = String(localized: "\(clock[ListeningClock.Cell(weekday: weekday, hour: spokenHour)]) plays")
            return String(localized: "\(ListeningClock.text(ofHour: spokenHour)): \(plays)")
        }
        let plays = String(localized: "\(clock.total(on: weekday)) plays")
        guard let hour = clock.peakHour(on: weekday) else { return plays }
        return String(localized: "\(plays), most around \(ListeningClock.text(ofHour: hour))")
    }

    private func select(at x: CGFloat) {
        guard width > 0 else { return }
        let hour = Int(x / (width + spacing) * 24)
        selected = ListeningClock.Cell(weekday: weekday, hour: min(23, max(0, hour)))
    }
}

/// How many plays an hour has, by its color and by its size.
private struct ClockSquare: View {
    let level: Int
    var isSelected = false

    private static let sizes = [0.22, 0.5, 0.68, 0.84, 1]
    private static let opacities = [0.25, 0.4, 0.6, 0.8, 1]

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                RoundedRectangle(cornerRadius: 3)
                    .fill(level == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                    .opacity(Self.opacities[level])
                    .scaleEffect(Self.sizes[level])
            }
            .overlay {
                if isSelected { RoundedRectangle(cornerRadius: 3).strokeBorder(.primary, lineWidth: 2) }
            }
    }
}

private struct ClockLegend: View {
    @ScaledMetric(relativeTo: .subheadline) private var width = 14

    var body: some View {
        HStack(spacing: 4) {
            Text("Few")
                .padding(.trailing, 2)
            ForEach(0..<5, id: \.self) { ClockSquare(level: $0).frame(width: width) }
            Text("Many")
                .padding(.leading, 2)
        }
        .foregroundStyle(.secondary)
        .fixedSize()
        .accessibilityHidden(true)
    }
}
