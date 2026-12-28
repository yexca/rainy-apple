#if os(macOS)
import RainyPlayer
import RainyScreens
import SwiftUI

struct PlayerBarContent: View {
    /// What there is room for, from the widest to the narrowest.
    enum Detail: CaseIterable { case everything, noVolume, onlyButtons }

    let detail: Detail
    @Environment(Account.self) private var account
    @Environment(PlayerPresentation.self) private var presentation

    private static let buttonSize = 32.0
    private var player: PlayerStore { account.player }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                Button("Previous", systemImage: "backward.fill") { player.previous() }
                if skips { SkipButton(player: player, direction: .back) }
                PlayPauseButton(player: player).font(.title2)
                if skips { SkipButton(player: player, direction: .forward) }
                Button("Next", systemImage: "forward.fill") { player.next() }
            }
            if let entry = player.current {
                Button { presentation.isExpanded = true } label: {
                    EntryCover(entry: entry, width: 40).frame(width: 40)
                }
                .buttonStyle(.plain)
                .help("Open Now Playing")
                .accessibilityLabel("Open Now Playing")
                if detail != .onlyButtons {
                    VStack(spacing: 2) {
                        HStack {
                            Text(entry.title).fontWeight(.medium)
                            Text(entry.artist).foregroundStyle(.quiet)
                            Spacer(minLength: 0)
                        }
                        .lineLimit(1)
                        PlaybackProgress(player: player, style: .inline)
                    }
                    // The ideal width decides what fits, and a long title must not.
                    .frame(minWidth: 160, idealWidth: 160, maxWidth: .infinity)
                    if let track = entry.track { StarButton(item: track) }
                }
            }
            if detail == .onlyButtons { Spacer(minLength: 0) }
            HStack(spacing: 4) {
                ForEach(PlayerPanel.allCases, id: \.self) { panel in
                    Button(String(localized: panel.title), systemImage: panel.symbol) {
                        presentation.toggleInspector(panel)
                    }
                    .buttonStyle(.icon(size: Self.buttonSize, isOn: isShown(panel)))
                    .help(Text(panel.title))
                }
            }
            if detail == .everything { VolumeControl(player: player) }
        }
        .buttonStyle(.icon(size: Self.buttonSize))
        .padding(.horizontal, 18)
    }

    private var skips: Bool { player.current?.isEpisode == true && detail != .onlyButtons }

    private func isShown(_ panel: PlayerPanel) -> Bool {
        presentation.showsInspector && presentation.inspected == panel
    }
}
#endif
