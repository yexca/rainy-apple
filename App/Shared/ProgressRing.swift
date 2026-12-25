import SwiftUI

/// How much of something is there, 0...1. The circle of the system does not show that on iOS.
struct ProgressRing: View {
    let progress: Double
    var width = 2.0

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.22), lineWidth: width)
            Circle()
                // Something is to be seen from the beginning.
                .trim(from: 0, to: max(0.04, min(progress, 1)))
                .stroke(.primary, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(width / 2)
    }
}
