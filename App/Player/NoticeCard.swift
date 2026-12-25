import SwiftUI

struct NoticeCard: View {
    let message: NoticeMessage

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: message.symbol)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(message.title)
                if let detail = message.detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.quiet)
                }
            }
            .font(.subheadline)
            if let action = message.action {
                Button(String(localized: action.title), action: action.perform)
                    .buttonStyle(.borderless)
                    .fontWeight(.semibold)
            }
            Button("Close", systemImage: "xmark", action: message.dismiss)
                .buttonStyle(.icon(size: 44, isQuiet: true))
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 4)
        .onGlass()
        .glassEffect(in: .rect(cornerRadius: 20))
        .frame(maxWidth: 520)
    }
}
