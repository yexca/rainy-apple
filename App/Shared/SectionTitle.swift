import SwiftUI

/// The heading of a part of a page, with room for a button.
struct SectionTitle<Accessory: View>: View {
    let title: LocalizedStringResource
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            accessory
        }
        .textCase(nil)
    }
}

extension SectionTitle where Accessory == EmptyView {
    init(_ title: LocalizedStringResource) {
        self.init(title: title) { EmptyView() }
    }
}
