import RainyScreens
import SwiftUI

/// The mixes of this day and this week, and what the month before was like.
struct ForYouShelf: View {
    let model: HomeModel
    @Environment(\.horizontalSizeClass) private var width

    /// The ones to show, and the ones on their way, so that nothing below them moves when they arrive.
    private var kinds: [Mix.Kind] {
        Mix.Kind.allCases.filter { model.suggestion($0) != nil || isComing($0) }
    }

    private func isComing(_ kind: Mix.Kind) -> Bool {
        model.mix(kind).value == nil && model.mix(kind).error == nil
    }

    var body: some View {
        if !kinds.isEmpty || model.recap != nil {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Made for You").pageMargins(.horizontal)
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(kinds, id: \.self) { kind in
                            if let mix = model.suggestion(kind) { MixCard(mix: mix) } else { MixCardPlaceholder() }
                        }
                        // At the end, because nobody knows that it comes before it is there.
                        if let recap = model.recap { RecapCard(recap: recap) }
                    }
                }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, width.pageMargin, for: .scrollContent)
            }
        }
    }
}
