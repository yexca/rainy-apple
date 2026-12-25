import Charts
import RainyModel
import RainyScreens
import SwiftUI

/// Plays or hours of listening over time.
struct TimelineChart: View {
    let overview: ListeningOverview
    let measure: ListeningModel.Measure
    @Environment(\.coverPalette) private var palette
    @State private var moment: Date?

    private var bucket: ListeningReport.Bucket { overview.report.bucket }
    private var selected: ListeningOverview.Interval? { moment.flatMap(overview.interval) }

    /// Where a label still has room before the end of the chart.
    private var lastLabel: Date {
        let bars = overview.timeline
        guard bars.count > 1, let first = bars.first?.start, let last = bars.last?.start else { return .distantFuture }
        let length = last.timeIntervalSince(first)
        return first + (length + length / Double(bars.count - 1)) * 0.88
    }

    /// As the server counts: its weeks begin on Monday.
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        return calendar
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(selected.map(text) ?? String(localized: "Select a bar to see its plays and time."))
                .font(.subheadline)
                .foregroundStyle(selected == nil ? AnyShapeStyle(.quiet) : AnyShapeStyle(.primary))
                .monospacedDigit()
                .accessibilityHidden(true)
            Chart(overview.timeline) { interval in
                BarMark(
                    x: .value("Period", interval.start, unit: bucket.unit, calendar: Self.calendar),
                    y: .value("Chart Value", interval.value(as: measure))
                )
                .foregroundStyle(.tint)
                .opacity(selected == nil || selected == interval ? 1 : 0.4)
            }
            .chartXSelection(value: $moment)
            // On the Mac, the bar below the pointer is the selected one without any gesture.
            #if os(iOS)
            // By itself, a selection would only last as long as the finger is there.
            .chartGesture { chart in
                SpatialTapGesture()
                    .onEnded { chart.selectXValue(at: $0.location.x) }
                    .simultaneously(
                        with: LongPressGesture(minimumDuration: 0.2)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .onChanged { step in
                                if case .second(_, let finger?) = step { chart.selectXValue(at: finger.location.x) }
                            }
                    )
            }
            #endif
            .chartXAxis {
                AxisMarks { mark in
                    AxisGridLine()
                    AxisTick()
                    if let start = mark.as(Date.self), start < lastLabel { label }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(minimumStride: measure == .plays ? 1 : 0, desiredCount: 4)) { _ in
                    AxisGridLine()
                    AxisTick()
                    label
                }
            }
            .frame(height: 200)
            // The numbers are above, in the size the listener wants.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            // Its own elements stand for several bars each.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Over Time")
            .accessibilityValue(selected.map(text) ?? String(localized: "\(overview.totals.plays) plays"))
            .accessibilityAdjustableAction(goThroughBars)
            .accessibilityChartDescriptor(TimelineSound(overview: overview, measure: measure))
        }
        // What was selected is another bar in another period.
        .onChange(of: overview.period) { moment = nil }
    }

    @AxisMarkBuilder private var label: some AxisMark {
        if let palette { AxisValueLabel().foregroundStyle(Color(palette.secondary)) } else { AxisValueLabel() }
    }

    private func text(for interval: ListeningOverview.Interval) -> String {
        let plays = String(localized: "\(interval.plays) plays")
        let detail = interval.plays == 0
            ? plays : String(localized: "\(plays) · \(interval.duration.lengthText)")
        return String(localized: "\(bucket.title(of: interval.start)): \(detail)")
    }

    private func goThroughBars(_ direction: AccessibilityAdjustmentDirection) {
        let bars = overview.timeline
        guard let last = bars.indices.last else { return }
        let index = bars.firstIndex { $0 == selected }
        switch direction {
        case .increment: moment = bars[index.map { min(last, $0 + 1) } ?? 0].start
        case .decrement: moment = bars[index.map { max(0, $0 - 1) } ?? last].start
        @unknown default: break
        }
    }
}

/// Lets VoiceOver play the chart as tones, and tell the value of each bar.
private struct TimelineSound: AXChartDescriptorRepresentable {
    let overview: ListeningOverview
    let measure: ListeningModel.Measure

    func makeChartDescriptor() -> AXChartDescriptor {
        let bars = overview.timeline.map { bar in
            (title: overview.report.bucket.title(of: bar.start), value: bar.value(as: measure))
        }
        let most = max(1, bars.map(\.value).max() ?? 1)
        let isInHours = measure == .hours
        return AXChartDescriptor(
            title: String(localized: "Over Time"), summary: nil,
            xAxis: AXCategoricalDataAxisDescriptor(
                title: String(localized: "Period"), categoryOrder: bars.map(\.title)
            ),
            yAxis: AXNumericDataAxisDescriptor(
                title: isInHours ? String(localized: "Hours") : String(localized: "Plays"),
                range: 0...most, gridlinePositions: []
            ) { $0.formatted(.number.precision(.fractionLength(0...1))) },
            series: [
                AXDataSeriesDescriptor(
                    name: "", isContinuous: false, dataPoints: bars.map { AXDataPoint(x: $0.title, y: $0.value) }
                )
            ]
        )
    }
}

extension ListeningOverview.Interval {
    fileprivate func value(as measure: ListeningModel.Measure) -> Double {
        switch measure {
        case .plays: Double(plays)
        case .hours: duration / 3600
        }
    }
}

extension ListeningReport.Bucket {
    fileprivate var unit: Calendar.Component {
        switch self {
        case .hour: .hour
        case .week: .weekOfYear
        case .month: .month
        default: .day
        }
    }

    /// `Fri, Oct 2`, `Week of Sep 28, 2026`, or `October 2026`.
    fileprivate func title(of start: Date) -> String {
        let style = Date.FormatStyle.dateTime
        return switch self {
        case .hour: start.formatted(style.weekday(.abbreviated).hour().minute())
        case .week: String(localized: "Week of \(start.formatted(style.year().month(.abbreviated).day()))")
        case .month: start.formatted(style.year().month(.wide))
        default: start.formatted(style.weekday(.abbreviated).month(.abbreviated).day())
        }
    }
}
