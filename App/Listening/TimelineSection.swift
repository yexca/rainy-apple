import RainyScreens
import SwiftUI

/// The chart over time, and what its bars stand for.
struct TimelineSection: View {
    @Bindable var model: ListeningModel
    let overview: ListeningOverview
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if textSize.isAccessibilitySize {
                SectionTitle("Over Time")
                picker
            } else {
                SectionTitle(title: "Over Time") { picker }
            }
            TimelineChart(overview: overview, measure: model.measure)
        }
    }

    private var picker: some View {
        Picker("Chart Value", selection: $model.measure) {
            Text("Plays").tag(ListeningModel.Measure.plays)
            Text("Hours").tag(ListeningModel.Measure.hours)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}
