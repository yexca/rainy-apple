import SwiftUI

struct MissingCover: View {
    let symbol: String

    var body: some View {
        Rectangle()
            .fill(Color.accentColor.opacity(0.22).gradient)
            .overlay {
                Image(systemName: symbol)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(0.36)
                    .foregroundStyle(Color.accentColor.opacity(0.75))
            }
    }
}
