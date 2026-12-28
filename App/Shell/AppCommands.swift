import RainyPlayer
import RainyScreens
import SwiftUI

/// The menu bar of the Mac, and the shortcuts of a keyboard at an iPad.
struct AppCommands: Commands {
    let app: AppModel
    @FocusedValue(\.openPage) private var openPage

    private var player: PlayerStore? { app.account?.player }

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("Search Library", systemImage: "magnifyingglass") { openPage?.search() }
                #if os(macOS)
                .keyboardShortcut("f")
                #endif
                .disabled(openPage == nil)
        }
        CommandMenu("Playback") {
            Button(player?.isPlaying == true ? "Pause" : "Play") { player?.togglePlayPause() }
                #if os(macOS)
                .keyboardShortcut(.space, modifiers: [])
                #else
                .keyboardShortcut("p", modifiers: [.command, .option])
                #endif
                .disabled(player?.current == nil)
            Button("Next") { player?.next() }
                .keyboardShortcut(.rightArrow)
                .disabled(player?.current == nil)
            Button("Previous") { player?.previous() }
                .keyboardShortcut(.leftArrow)
                .disabled(player?.current == nil)
            if let player {
                Divider()
                Group {
                    SkipButton(player: player, direction: .back)
                        .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                    SkipButton(player: player, direction: .forward)
                        .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                    EpisodeSpeedPicker(player: player)
                }
                .disabled(player.current?.isEpisode != true)
                Divider()
                PlaybackModeItems(player: player)
            }
        }
    }
}
