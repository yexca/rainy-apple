import SwiftUI

struct NoticeCard: View {
    let message: NoticeMessage
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        let isLarge = textSize.isAccessibilitySize
        Group {
            // An iPhone on its side has the width for one row, but not the height for two.
            if isLarge && height != .compact {
                // The words need the whole width, so the symbol gives way.
                VStack(alignment: .leading, spacing: 0) {
                    words
                        .padding(.top, 8)
                        .padding(.trailing, 8)
                    HStack(spacing: 12) {
                        action
                        Spacer()
                        close
                    }
                    .layoutPriority(1)
                }
            } else {
                HStack(spacing: 12) {
                    if !isLarge {
                        Image(systemName: message.symbol)
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                    }
                    words
                    action
                    close
                }
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 4)
        .onGlass()
        .glassEffect(in: .rect(cornerRadius: 20))
        .frame(maxWidth: isLarge ? 800 : 520)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(message.title)
                .layoutPriority(1)
            if let detail = message.detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.quiet)
            }
        }
        .font(.subheadline)
    }

    @ViewBuilder private var action: some View {
        if let action = message.action {
            Button(String(localized: action.title), action: action.perform)
                .buttonStyle(.borderless)
                .fontWeight(.semibold)
                .lineLimit(1)
                .fixedSize()
        }
    }

    private var close: some View {
        Button("Close", systemImage: "xmark", action: message.dismiss)
            .buttonStyle(.icon(size: 44, isQuiet: true))
    }
}
