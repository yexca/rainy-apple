import SwiftUI

/// The picture above the lines to choose from, or next to them where there is no height.
struct ShareSheetLayout<Preview: View, Subject: View, Lines: View>: View {
    /// Without lyrics there is nothing but the cover.
    let hasLyrics: Bool
    /// The lines get as much room as the picture.
    let showsLines: Bool
    @ViewBuilder let preview: Preview
    @ViewBuilder let subject: Subject
    @ViewBuilder let lines: Lines

    #if os(iOS)
    @Environment(\.verticalSizeClass) private var height
    private var isLow: Bool { height == .compact }
    #else
    private let isLow = false
    #endif

    var body: some View {
        let layout = isLow ? AnyLayout(HStackLayout(spacing: 20)) : AnyLayout(VStackLayout(spacing: 0))
        VStack(spacing: 12) {
            // At the top, where it stays when the lines come and go.
            if hasLyrics, !isLow { subject.padding(.horizontal) }
            layout {
                preview
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(isLow ? .vertical : [.horizontal, .bottom])
                if hasLyrics, isLow || showsLines {
                    VStack(spacing: 8) {
                        if isLow { subject.padding(.horizontal) }
                        if showsLines { lines }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .padding(.top, isLow ? 0 : 12)
    }
}
