import RainyModel
import RainyPlayer
import SwiftUI

struct PlaybackSettings: View {
    @Bindable var player: PlayerStore

    var body: some View {
        Section {
            QualityPicker(title: quality, quality: $player.settings.quality)
            QualityPicker(title: meteredQuality, quality: $player.settings.meteredQuality)
            Picker("Conversion Format", selection: $player.settings.transcodeFormat) {
                ForEach(StreamFormat.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .quietValue()
        } header: {
            Text("Quality")
                .foregroundStyle(.sectionTitle)
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("""
                Original plays your files as they are. Songs above the limit, and formats this device can’t play, are \
                converted by the server.
                """)
                Text(meteredNetworks)
            }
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
    // A Mac has no cellular network of its own, but it can be on the hotspot of a phone.
    #if os(macOS)
    private let quality: LocalizedStringResource = "Streaming Quality"
    private let meteredQuality: LocalizedStringResource = "Quality over Personal Hotspots"
    private let meteredNetworks: LocalizedStringResource = """
    Networks in Low Data Mode count as personal hotspots. A change applies from the next song on.
    """
    #else
    private let quality: LocalizedStringResource = "Quality over Wi-Fi"
    private let meteredQuality: LocalizedStringResource = "Quality over Cellular"
    private let meteredNetworks: LocalizedStringResource = """
    Personal hotspots and networks in Low Data Mode count as cellular. A change applies from the next song on.
    """
    #endif
}
