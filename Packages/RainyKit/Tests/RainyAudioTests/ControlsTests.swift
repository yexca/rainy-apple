import CoreGraphics
import Foundation
import MediaPlayer
import RainyModel
import RainyPlayer
import Synchronization
import Testing
@testable import KitSupport
@testable import RainyAudio

/// A cover source that answers when a test says so.
private final class Covers: Sendable {
    private let state = Mutex<(requests: [String], isAway: Bool)>(([], false))
    let gates = ["slow": Gate(), "slow and broken": Gate()]

    var requests: [String] { state.withLock { $0.requests } }
    /// Whether nobody answers.
    var isAway: Bool {
        get { state.withLock { $0.isAway } }
        set { state.withLock { $0.isAway = newValue } }
    }

    func load(_ id: String, _ size: Int) async -> Data? {
        state.withLock { $0.requests.append(id) }
        await gates[id]?.pass()
        return id.hasSuffix("broken") || isAway ? nil : pictureFile(width: id == "slow" ? 8 : 16)
    }
}

@Suite(.uncrowded)
@MainActor
struct ControlsTests {
    private let center = FakeCenter()
    private let covers = Covers()
    private let controls: SystemMediaControls

    init() { controls = SystemMediaControls(center: center, loadCover: covers.load) }

    /// Shows a picture with this width where a cover is missing.
    private func controls(placeholderWidth width: @escaping @MainActor (QueueEntry) -> Int?) -> SystemMediaControls {
        SystemMediaControls(center: center, loadCover: covers.load) { width($0).flatMap(picture) }
    }

    private func info(
        _ title: String = "Title",
        cover: String = "",
        position: TimeInterval = 10,
        isPlaying: Bool = true
    ) -> NowPlayingInfo {
        var track = Track(id: "t")
        (track.title, track.artist, track.album, track.coverArt) = (title, "Artist", "Album", cover)
        track.duration = 200
        return NowPlayingInfo(entry: QueueEntry(track), position: position, isPlaying: isPlaying)
    }

    private let station = NowPlayingInfo(
        entry: QueueEntry(RadioStation(id: "r", name: "Station", streamUrl: "")), position: 10, isPlaying: true
    )

    private func wait(for what: Comment, until isDone: () -> Bool) async throws {
        var patience = Patience(.seconds(20))
        while !isDone() {
            let isEarly = patience.lasts()
            try #require(isEarly, what)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func `a song is shown with everything the system asks for`() {
        controls.show(info())
        #expect(center.last[MPMediaItemPropertyTitle] as? String == "Title")
        #expect(center.last[MPMediaItemPropertyArtist] as? String == "Artist")
        #expect(center.last[MPMediaItemPropertyAlbumTitle] as? String == "Album")
        #expect(center.last[MPMediaItemPropertyPlaybackDuration] as? Double == 200)
        #expect(center.last[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 1)
        #expect(center.last[MPNowPlayingInfoPropertyIsLiveStream] as? Bool == false)
        #expect(near(center.elapsed, 10, within: 0.05))
        #expect(center.isPlaying)
        #expect(center.offered == .song)
    }

    @Test func `the clock stands still while paused`() {
        controls.show(info(isPlaying: false))
        #expect(center.last[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 0)
        #expect(center.elapsed == 10)
        #expect(center.isPlaying == false)
    }

    @Test func `an episode has its speed and offers skipping`() async throws {
        var episode = Track(id: "e")
        (episode.duration, episode.program) = (3600, true)
        var info = NowPlayingInfo(entry: QueueEntry(episode), position: 10, rate: 2, isPlaying: true)
        controls.show(info)
        #expect(center.last[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 2)
        #expect(center.last[MPNowPlayingInfoPropertyDefaultPlaybackRate] as? Double == 2)
        #expect(center.offered == .episode)
        try await Task.sleep(for: .milliseconds(300))
        controls.placeholdersChanged()
        #expect(try #require(center.elapsed) >= 10.6, "The clock runs with the speed")
        info.isPlaying = false
        controls.show(info)
        #expect(center.last[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 0)
    }

    @Test func `a live stream has no length and offers no seeking`() {
        controls.show(station)
        #expect(center.last[MPMediaItemPropertyPlaybackDuration] == nil)
        #expect(center.last[MPNowPlayingInfoPropertyIsLiveStream] as? Bool == true)
        #expect(center.offered == .live)
    }

    @Test func `nothing is shown and offered when nothing plays`() throws {
        controls.show(info())
        controls.show(nil)
        #expect(try #require(center.published.last) == nil)
        #expect(center.isPlaying == false)
        #expect(center.offered == OfferedCommands.none)
    }

    @Test func `controls that go away clear only what they show`() throws {
        var controls: SystemMediaControls? = SystemMediaControls(center: center) { _, _ in nil }
        controls?.show(info())
        controls = nil
        #expect(try #require(center.published.last) == nil)

        controls = SystemMediaControls(center: center) { _, _ in nil }
        controls?.show(info())
        controls?.show(nil)
        self.controls.show(info("Another account"))
        controls = nil
        #expect(center.last[MPMediaItemPropertyTitle] as? String == "Another account")
    }

    @Test func `commands are passed on`() {
        var commands: [RemoteCommand] = []
        controls.onCommand = { commands.append($0) }
        center.onCommand?(.next)
        center.onCommand?(.seek(to: 12))
        #expect(commands == [.next, .seek(to: 12)])
    }

    @Test func `the cover follows when it has arrived, without turning the clock back`() async throws {
        controls.show(info(cover: "slow", position: 10))
        #expect(center.artwork == nil)
        try await Task.sleep(for: .milliseconds(300))
        await covers.gates["slow"]?.open()
        try await wait(for: "the cover") { center.artwork != nil }
        #expect(center.published.count == 2)
        #expect(try #require(center.elapsed) >= 10.3)
    }

    @Test func `the framework may ask for the picture on any thread`() async throws {
        controls.show(info(cover: "one"))
        try await wait(for: "the cover") { center.artwork != nil }
        let artwork = try #require(center.artwork)
        // The framework does the same with it, and nobody changes it.
        nonisolated(unsafe) let shared = artwork
        let width = await Task.detached { shared.image(at: CGSize(width: 16, height: 16))?.size.width }.value
        #expect(width == 16)
    }

    @Test func `a cover that arrives after its song is dropped`() async throws {
        controls.show(info("First", cover: "slow"))
        try await wait(for: "the request") { covers.requests == ["slow"] }
        controls.show(info("Second", cover: "one"))
        try await wait(for: "the second cover") { center.artwork != nil }
        await covers.gates["slow"]?.open()
        try await Task.sleep(for: .milliseconds(200))
        #expect(center.artwork?.bounds.width == 16)
        #expect(center.last[MPMediaItemPropertyTitle] as? String == "Second")
    }

    @Test func `the same cover is requested once`() async throws {
        controls.show(info("First", cover: "one"))
        controls.show(info("First", cover: "one", isPlaying: false))
        try await wait(for: "the cover") { center.artwork != nil }
        controls.show(info("Second", cover: "one"))
        #expect(center.artwork != nil)
        controls.show(info("Third"))
        #expect(center.artwork == nil)
        #expect(covers.requests == ["one"])
    }

    @Test func `a cover that could not be loaded is tried again`() async throws {
        controls.show(info(cover: "broken"))
        try await wait(for: "the request") { covers.requests.count == 1 }
        try await Task.sleep(for: .milliseconds(100))
        controls.show(info(cover: "broken", isPlaying: false))
        try await wait(for: "another request") { covers.requests.count == 2 }
    }
    // MARK: Without a cover

    @Test func `something stands in for a cover that is not there`() {
        let controls = controls { $0.isLive ? 5 : 6 }
        controls.show(info("Song"))
        #expect(center.artwork?.bounds.width == 6)
        controls.show(station)
        #expect(center.artwork?.bounds.width == 5)
        #expect(center.published.count == 2, "At once, and nobody was asked for a cover")
        #expect(covers.requests == [])
    }

    @Test func `the framework may ask for what stands in on any thread, too`() async throws {
        let controls = controls { _ in 6 }
        controls.show(info())
        let artwork = try #require(center.artwork)
        // The framework does the same with it, and nobody changes it.
        nonisolated(unsafe) let shared = artwork
        let width = await Task.detached { shared.image(at: CGSize(width: 6, height: 6))?.size.width }.value
        #expect(width == 6)
    }

    @Test func `nothing stands in for a cover on its way`() async throws {
        let controls = controls { _ in 6 }
        controls.show(info(cover: "slow"))
        try await wait(for: "the request") { covers.requests == ["slow"] }
        controls.show(info(cover: "slow", isPlaying: false))
        #expect(center.artwork == nil)
        await covers.gates["slow"]?.open()
        try await wait(for: "the cover") { center.artwork != nil }
        #expect(center.published.allSatisfy { info in
            let artwork = info?[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork
            return artwork == nil || artwork?.bounds.width == 8
        })
    }

    @Test func `a cover that could not be loaded takes its place when it can`() async throws {
        let controls = controls { _ in 6 }
        covers.isAway = true
        let song = info(cover: "one")
        controls.show(song)
        #expect(center.artwork == nil)
        try await wait(for: "what stands in") { center.artwork?.bounds.width == 6 }
        let standIn = center.artwork

        covers.isAway = false
        var paused = song
        paused.isPlaying = false
        controls.show(paused)
        #expect(center.artwork === standIn, "It stays while the cover is tried again")
        try await wait(for: "the cover") { center.artwork?.bounds.width == 16 }
        #expect(covers.requests == ["one", "one"])
        #expect(!center.isPlaying)
    }

    @Test func `what fails for the song before changes nothing`() async throws {
        let controls = controls { _ in 6 }
        controls.show(info("First", cover: "slow and broken"))
        try await wait(for: "the request") { covers.requests == ["slow and broken"] }
        controls.show(info("Second", cover: "slow"))
        await covers.gates["slow and broken"]?.open()
        try await Task.sleep(for: .milliseconds(200))
        #expect(center.artwork == nil)
        #expect(center.published.count == 2)
        await covers.gates["slow"]?.open()
        try await wait(for: "the second cover") { center.artwork?.bounds.width == 8 }
    }

    @Test func `the listener turns what stands in off and on`() {
        let standIn = StandIn(width: 6)
        let controls = controls { _ in standIn.width }
        controls.placeholdersChanged()
        #expect(center.published.isEmpty, "Nothing plays")
        controls.show(info(isPlaying: false))
        #expect(center.artwork != nil)
        standIn.width = nil
        controls.placeholdersChanged()
        #expect(center.artwork == nil)
        #expect(center.last[MPMediaItemPropertyTitle] as? String == "Title")
        standIn.width = 7
        controls.placeholdersChanged()
        #expect(center.artwork?.bounds.width == 7)
    }
}
