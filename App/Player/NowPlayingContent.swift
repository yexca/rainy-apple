import RainyPlayer
import RainyScreens
import SwiftUI

/// The cover, the controls, and the lyrics or the queue, arranged for the space there is.
struct NowPlayingContent: View {
    enum Arrangement {
        /// One below the other. The lyrics or the queue take the cover's place.
        case column
        /// Next to each other, because a phone on its side has no height. The cover gives way here too.
        case row
        /// Everything at once.
        case columns

        init(_ size: CGSize) {
            self = if size.width < 640 || size.width < size.height * 0.9 { .column }
            else if size.height < 500 { .row }
            else { .columns }
        }
    }

    let entry: QueueEntry
    let arrangement: Arrangement

    @Environment(Account.self) private var account
    @Environment(PlayerPresentation.self) private var presentation
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        Group {
            switch arrangement {
            case .column:
                VStack(spacing: 20) {
                    coverOrPanel
                    NowPlayingControls(entry: entry)
                        .frame(maxWidth: 520)
                }
                .padding(.horizontal, 24)
            case .row:
                HStack(spacing: 32) {
                    coverOrPanel
                        .frame(maxWidth: .infinity)
                    NowPlayingControls(entry: entry)
                        .frame(maxWidth: 400)
                }
                .padding(.horizontal, 24)
            case .columns:
                HStack(spacing: 40) {
                    VStack(spacing: 20) {
                        cover
                        NowPlayingControls(entry: entry)
                    }
                    .frame(maxWidth: 480)
                    if let panel = presentation.panel {
                        PanelView(panel: panel)
                            .frame(maxWidth: 560)
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, 40)
            }
        }
        .padding(.bottom, 12)
        .animation(reducesMotion ? nil : .smooth, value: presentation.panel)
    }

    @ViewBuilder private var coverOrPanel: some View {
        if let panel = presentation.panel {
            PanelView(panel: panel)
                .transition(.opacity)
        } else {
            cover
        }
    }

    /// While the music rests, the cover is a little smaller.
    private var coverScale: Double { account.player.isPlaying || reducesMotion ? 1 : 0.86 }

    private var cover: some View {
        EntryCover(entry: entry, width: 420, cornerRadius: 16)
            .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
            .scaleEffect(coverScale)
            .animation(.spring(duration: 0.5, bounce: 0.35), value: coverScale)
            .frame(maxWidth: 480, maxHeight: .infinity)
            .padding(.vertical, 8)
    }
}
