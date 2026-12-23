import RainyModel
import RainyScreens
import SwiftUI

/// The picture of a station. It is drawn here, because the app asks nobody for the station's own.
struct StationArt: View {
    let station: RadioStation
    var cornerRadius: CGFloat = 8
    /// False where something else is drawn on it.
    var showsSymbol = true

    var body: some View {
        let colors = [
            Color(hue: station.hue, saturation: 0.62, brightness: 0.78),
            Color(hue: (station.hue + 0.07).truncatingRemainder(dividingBy: 1), saturation: 0.78, brightness: 0.52),
        ]
        Rectangle()
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(0.5)
                    .foregroundStyle(.white)
                    .opacity(showsSymbol ? 1 : 0)
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(.primary.opacity(0.08))
            }
            .accessibilityHidden(true)
    }
}
