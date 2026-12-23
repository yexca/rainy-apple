import SwiftUI

/// The shape of a grid whose covers are on their way.
struct GridPlaceholder: View {
    var body: some View {
        ScrollView {
            CoverGrid {
                ForEach(0..<18, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 10)
                            .aspectRatio(1, contentMode: .fit)
                        Capsule().frame(height: 10)
                        Capsule().frame(width: 80, height: 8)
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
