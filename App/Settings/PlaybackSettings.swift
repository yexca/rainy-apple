import RainyModel
import RainyPlayer
import SwiftUI

struct PlaybackSettings: View {
    @Bindable var player: PlayerStore

    var body: some View {
        Section {
            Picker("Streaming Quality", selection: $player.settings.quality) {
                ForEach(StreamQuality.allCases, id: \.self) { quality in
                    if let limit = quality.bitrateLimit {
                        Text("\(limit) kbps").tag(quality)
                    } else {
                        Text("Original").tag(quality)
                    }
                }
            }
            .quietValue()
            Picker("Conversion Format", selection: $player.settings.transcodeFormat) {
                ForEach(StreamFormat.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .quietValue()
        } header: {
            Text("Quality")
                .foregroundStyle(.sectionTitle)
        } footer: {
            Text("""
            Original plays your files as they are. Songs above the limit, and formats this device can’t play, are \
            converted by the server.
            """)
            .foregroundStyle(.sectionTitle)
        }
        Section {
            Picker("Volume Normalization", selection: $player.settings.replayGain) {
                Text("Off").tag(ReplayGainMode.off)
                Text("Song").tag(ReplayGainMode.track)
                Text("Album").tag(ReplayGainMode.album)
            }
            .quietValue()
            Toggle("Preload Next Song", isOn: $player.settings.preloadsNext)
        } footer: {
            Text("Normalization evens out loudness between songs or albums.")
                .foregroundStyle(.sectionTitle)
        }
        Section {
            Toggle("Skip Long Songs", isOn: $player.settings.skipsLongTracks)
            if player.settings.skipsLongTracks {
                Stepper(value: $player.settings.longTrackMinutes, in: 1...120) {
                    LabeledContent("Long Song Length") { Text("\(player.settings.longTrackMinutes) min") }
                }
            }
            Toggle("Skip Instrumental Versions", isOn: $player.settings.skipsInstrumentals)
        } footer: {
            Text("""
            Leaves these songs out when you play a list or add songs to the queue. A song you pick yourself always \
            plays.
            """)
            .foregroundStyle(.sectionTitle)
        }
        Section {
            Toggle("Stop When You’re Away", isOn: $player.settings.stopsWhenAway)
            if player.settings.stopsWhenAway {
                Stepper(value: $player.settings.awayMinutes, in: 5...240, step: 5) {
                    LabeledContent("Time Without Activity") { Text("\(player.settings.awayMinutes) min") }
                }
            }
        } footer: {
            Text("Pauses the music when you haven’t used Rainy for a while. Settings are saved on this device only.")
                .foregroundStyle(.sectionTitle)
        }
    }
}
