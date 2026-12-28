import RainyPlayer
import RainyScreens
import SwiftUI

/// Lyrics with times follow the music until the listener scrolls, and again a little later.
struct LyricLines: View {
    let sheet: LyricSheet
    let entry: QueueEntry
    let player: PlayerStore

    @AppStorage("showsLyricTranslations") private var showsTranslations = true
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ShareRequest.self) private var share
    @State private var active: LyricSheet.Line.ID?
    @State private var isFollowing = true
    @State private var isTouched = false

    private struct Following: Equatable {
        var clock: PlaybackClock
        var isInBackground: Bool
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(sheet.lines) { line in
                        LyricLineView(line: line, isActive: line.id == active, isSynced: sheet.isSynced,
                                      showsTranslations: showsTranslations) {
                            if let start = line.start { player.seek(to: start) }
                            isFollowing = true
                        }
                        .id(line.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 40)
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { isFollowing = false }
                isTouched = phase != .idle
            }
            .onChange(of: active) { center(active, proxy) }
            .onChange(of: isFollowing) { if isFollowing { center(active, proxy) } }
        }
        .overlay(alignment: .topTrailing) {
            VStack(alignment: .trailing, spacing: 8) {
                if sheet.hasTranslations {
                    Button(showsTranslations ? "Hide Translation" : "Show Translation", systemImage: "translate") {
                        showsTranslations.toggle()
                    }
                }
                Button("Share Lyrics", systemImage: "square.and.arrow.up") {
                    share.song = SongToShare(entry, line: active ?? 0)
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .padding(.horizontal, 8)
            // Below the edge that fades in Now Playing.
            .padding(.top, 24)
        }
        .task(id: Following(clock: player.clock, isInBackground: scenePhase == .background)) { await follow() }
        .task(id: isTouched) { await followAgain() }
    }

    private func center(_ line: LyricSheet.Line.ID?, _ proxy: ScrollViewProxy) {
        guard isFollowing, let line else { return }
        withAnimation(reducesMotion ? nil : .smooth) { proxy.scrollTo(line, anchor: .center) }
    }

    /// Wakes up when the next line begins, but not behind a locked screen, where music plays for hours.
    private func follow() async {
        while !Task.isCancelled, scenePhase != .background {
            let position = player.clock.position()
            active = sheet.activeLine(at: position)?.id
            guard player.clock.isRunning, let next = sheet.nextStart(after: position) else { return }
            try? await Task.sleep(for: .seconds(next - position))
        }
    }

    private func followAgain() async {
        guard !isTouched, !isFollowing, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
        isFollowing = true
    }
}
