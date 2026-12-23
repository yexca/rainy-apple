import RainyScreens
import SwiftUI

/// Tells whether the listener never played anything, or only not in this period.
struct NoPlays: View {
    let model: ListeningModel

    var body: some View {
        if model.hasNeverPlayed == true {
            ContentUnavailableView(
                "No Plays Yet", systemImage: "chart.bar",
                description: Text(
                    "Songs from Rainy and connected apps appear here once you have played half of them, or 4 minutes.")
            )
        } else {
            ContentUnavailableView(
                "No Plays in This Period", systemImage: "chart.bar",
                description: Text("Choose a longer period, or play some music.")
            )
        }
    }
}

extension View {
    /// Shows that content belongs to another period, whose own is on its way.
    func outdated(_ isOutdated: Bool) -> some View {
        animation(.easeOut(duration: 0.2)) { $0.opacity(isOutdated ? 0.4 : 1) }
    }
}
