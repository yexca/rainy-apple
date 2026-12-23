import SwiftUI

/// The shape of a list whose rows are on their way.
struct RowsPlaceholder: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForEach(0..<12, id: \.self) { _ in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 6)
                            .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 8) {
                            Capsule().frame(width: 180, height: 10)
                            Capsule().frame(width: 110, height: 8)
                        }
                        Spacer()
                    }
                }
            }
            .pageMargins()
        }
        .foregroundStyle(.fill.tertiary)
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
        .appearsLate()
    }
}
