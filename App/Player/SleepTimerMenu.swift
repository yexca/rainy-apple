import RainyPlayer
import SwiftUI

/// Stops the music after a time, at the end of the song, or when nobody is there.
struct SleepTimerMenu: View {
    @Bindable var player: PlayerStore

    private var isOn: Bool { player.stopTimer.sleep != nil }

    var body: some View {
        Menu("Auto-Stop Timer", systemImage: isOn ? "moon.zzz.fill" : "moon.zzz") {
            switch player.stopTimer.sleep {
            case .at(let date):
                Section("Stops at \(date, format: .dateTime.hour().minute())") {
                    Button("15 More Minutes", systemImage: "plus") { player.extendSleep(byMinutes: 15) }
                    turnOff
                }
            case .endOfEntry:
                Section("Stops at the End of This Song") { turnOff }
            case nil:
                Section("Stop Playback") {
                    ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                        Button("In \(minutes) Minutes") { player.sleep(afterMinutes: minutes) }
                    }
                    Button("At the End of This Song") { player.sleepAtEndOfEntry() }
                }
            }
            Toggle("When You’re Away", isOn: $player.settings.stopsWhenAway)
        }
        .menuOrder(.fixed)
    }

    private var turnOff: some View {
        Button("Turn Off", systemImage: "xmark") { player.cancelSleep() }
    }
}
