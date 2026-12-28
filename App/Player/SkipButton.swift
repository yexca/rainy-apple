import RainyPlayer
import SwiftUI

/// Moves by some seconds in an episode.
struct SkipButton: View {
    enum Direction { case back, forward }

    let player: PlayerStore
    let direction: Direction

    var body: some View {
        switch direction {
        case .back:
            Button("Back \(Int(EpisodeSkip.back)) Seconds", systemImage: "gobackward.15") {
                player.skip(by: -EpisodeSkip.back)
            }
            .disabled(!player.canSkip)
        case .forward:
            Button("Forward \(Int(EpisodeSkip.forward)) Seconds", systemImage: "goforward.30") {
                player.skip(by: EpisodeSkip.forward)
            }
            .disabled(!player.canSkip)
        }
    }
}
