import RainyScreens
import SwiftUI

/// All periods to choose from. Months without any play yet are not among them.
struct PeriodMenu: View {
    let model: ListeningModel

    var body: some View {
        Menu {
            ForEach(ListeningPeriod.recent, id: \.self, content: item)
            if let span = model.span {
                Divider()
                ForEach(span.years, id: \.self) { year in
                    Menu(ListeningPeriod.year(year).title) {
                        item(.year(year), title: String(localized: "Whole Year"))
                        Divider()
                        ForEach(months(of: year, in: span), id: \.self) { month in
                            item(.month(month), title: month.date.monthText(withYear: false))
                        }
                    }
                }
            }
        } label: {
            Label(model.period.title, systemImage: "calendar")
                .labelStyle(.titleAndIcon)
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .fixedSize()
        .accessibilityLabel("Period")
        .accessibilityValue(model.period.title)
    }

    private func item(_ period: ListeningPeriod) -> some View { item(period, title: period.title) }

    /// A picker would need all of its choices in one menu.
    private func item(_ period: ListeningPeriod, title: String) -> some View {
        Toggle(title, isOn: Binding { model.period == period } set: { if $0 { model.period = period } })
    }

    /// The latest one first, as the years.
    private func months(of year: Int, in span: ListeningSpan) -> [CalendarMonth] {
        (1...12).reversed().map { CalendarMonth(year: year, month: $0) }.filter { span.contains(.month($0)) }
    }
}
