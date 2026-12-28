import RainyPlayer
import SwiftUI

/// Where the song is, and the way to another part of it.
struct PlaybackProgress: View {
    enum Style { case stacked, inline }

    let player: PlayerStore
    var style = Style.stacked

    @Environment(\.scenePhase) private var phase
    @State private var position = 0.0
    @State private var isDragging = false

    private struct Ticking: Equatable {
        var clock: PlaybackClock
        var isPaused: Bool
    }

    /// The listener moves the slider, or the screen is locked, where music plays for hours.
    private var isPaused: Bool { isDragging || phase == .background }

    var body: some View {
        if player.current?.isLive == true {
            Label("Live", systemImage: "dot.radiowaves.left.and.right")
                .font(.callout.weight(.medium))
        } else {
            content
                .monospacedDigit()
                .task(id: Ticking(clock: player.clock, isPaused: isPaused)) { await follow() }
        }
    }

    private var duration: Double { player.current?.duration ?? 0 }

    @ViewBuilder private var content: some View {
        switch style {
        case .stacked:
            VStack(spacing: 4) {
                slider
                HStack {
                    Text(position.clockText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                    if let track = player.current?.track { SoundBadge(track: track, conversion: player.conversion) }
                    Text(verbatim: duration > 0 ? "-" + max(0, duration - position).clockText : "")
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityHidden(true)
                }
                .font(.caption)
                .foregroundStyle(.quiet)
            }
        case .inline:
            HStack(spacing: 8) {
                Text(position.clockText).frame(minWidth: 36, alignment: .trailing)
                slider
                Text(duration.clockText).frame(minWidth: 36, alignment: .leading)
            }
            .font(.caption)
            .foregroundStyle(.quiet)
        }
    }

    private var slider: some View {
        Slider(value: $position, in: 0...max(duration, 1)) {
            Text("Playback Position")
        } onEditingChanged: { isEditing in
            isDragging = isEditing
            if !isEditing { player.seek(to: position) }
        }
        .labelsHidden()
        .controlSize(.mini)
        .tint(style == .stacked ? .white : nil)
        .disabled(duration == 0)
        #if os(iOS)
        // By itself, a slider moves by a tenth of the song. On a Mac, this would no longer be a slider.
        .accessibilityElement()
        .accessibilityLabel("Playback Position")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 15.0 : -15.0
            position = min(max(0, position + step), duration)
            player.seek(to: position)
        }
        #endif
        .accessibilityValue("\(position.spokenText) of \(duration.spokenText)")
    }

    /// The player says when the clock starts, stops, or jumps. In between, the time is asked for twice a second.
    private func follow() async {
        guard !isPaused else { return }
        repeat {
            position = min(player.clock.position(), max(duration, 1))
            guard player.clock.isRunning else { return }
            try? await Task.sleep(for: .milliseconds(500))
        } while !Task.isCancelled
    }
}
