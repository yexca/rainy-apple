import RainyScreens
import SwiftUI

/// Chooses the column and the period.
struct ListeningBar: View {
    @Bindable var model: ListeningModel
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let isStacked = width == .compact || textSize.isAccessibilitySize
        let layout = isStacked ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 20))
        layout {
            Picker("Listening", selection: $model.column) {
                Text("Overview").tag(ListeningModel.Column.overview)
                Text("History").tag(ListeningModel.Column.history)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            #if os(macOS)
            // The system keeps it small there and would center it in the room it does not use.
            .fixedSize()
            #else
            .frame(maxWidth: isStacked ? 420 : 260)
            #endif
            PeriodRow(model: model)
                .frame(maxWidth: .infinity)
        }
        .pageMargins(.horizontal)
        .padding(.vertical, 8)
        // It stays above the page, which needs the room.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// The period, with its neighbors or its days.
private struct PeriodRow: View {
    let model: ListeningModel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                period
                Spacer(minLength: 0)
                surroundings
            }
            VStack(alignment: .leading, spacing: 4) {
                period
                surroundings
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The page below does not move when the arrows come and go.
        .frame(minHeight: 44)
    }

    private var period: some View {
        HStack(spacing: 12) {
            PeriodMenu(model: model)
            if model.isOutdated {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Loading")
                    .appearsLate()
            }
        }
    }

    @ViewBuilder
    private var surroundings: some View {
        if let days = model.days {
            Text(days.text(on: model.today?.day))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        if let titles = model.period.neighborTitles {
            HStack(spacing: 0) {
                neighbor(-1, titles.previous, symbol: "chevron.backward")
                neighbor(1, titles.next, symbol: "chevron.forward")
            }
            // The symbols end where the page does, not the room for the finger around them.
            .padding(.horizontal, -12)
        }
    }

    private func neighbor(_ offset: Int, _ title: LocalizedStringResource, symbol: String) -> some View {
        let period = model.span?.neighbor(of: model.period, offset)
        return Button(String(localized: title), systemImage: symbol) {
            if let period { model.period = period }
        }
        .buttonStyle(.icon)
        .disabled(period == nil)
        .help(Text(title))
    }
}
