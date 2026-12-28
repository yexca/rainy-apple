import SwiftUI

/// The lyrics or the queue in Now Playing. Its edges fade, because nothing else separates it from the controls.
struct PanelView: View {
    let panel: PlayerPanel

    var body: some View {
        Group {
            switch panel {
            case .lyrics: LyricsView()
            case .queue: QueueView()
            }
        }
        // Lists and lyrics have margins of their own.
        .padding(.horizontal, -16)
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 24)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24)
            }
            // As wide as what it covers.
            .padding(.horizontal, -16)
        }
    }
}
