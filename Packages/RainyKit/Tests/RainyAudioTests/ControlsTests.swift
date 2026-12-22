import CoreGraphics
import ImageIO
import MediaPlayer
import RainyPlayer
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import RainyAudio

/// Stands in for the system, so that the user's own playback stays on their lock screen.
@MainActor
private final class FakeCenter: MediaCenter {
    var onCommand: (@MainActor (RemoteCommand) -> Void)?
    private(set) var published: [[String: Any]?] = []
    private(set) var isPlaying = false
    private(set) var offered: OfferedCommands?

    var last: [String: Any] { published.last.flatMap { $0 } ?? [:] }
    var artwork: MPMediaItemArtwork? { last[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork }
    var elapsed: Double? { last[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double }

    func publish(_ info: [String: Any]?, isPlaying: Bool) {
        published.append(info)
        self.isPlaying = isPlaying
    }

    func offer(_ commands: OfferedCommands) { offered = commands }
}

/// A cover source that answers when a test says so.
private final class Covers: Sendable {
    private let state = Mutex<[String]>([])
    let gates = ["slow": Gate()]

    var requests: [String] { state.withLock { $0 } }

    func load(_ id: String, _ size: Int) async -> Data? {
        state.withLock { $0.append(id) }
        await gates[id]?.pass()
        return id == "broken" ? nil : picture(width: id == "slow" ? 8 : 16)
    }

    private func picture(width: Int) -> Data? {
        let data = NSMutableData()
        guard let context = CGContext(
            data: nil, width: width, height: width, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let image = context.makeImage(), let file = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }
}

@MainActor
struct ControlsTests {
    private let center = FakeCenter()
    private let covers = Covers()
    private let controls: SystemMediaControls

    init() { controls = SystemMediaControls(center: center, loadCover: covers.load) }

    private func info(
        _ title: String = "Title",
        cover: String = "",
        duration: TimeInterval? = 200,
        position: TimeInterval = 10,
        isPlaying: Bool = true
    ) -> NowPlayingInfo {
        NowPlayingInfo(
            title: title, artist: "Artist", album: "Album", coverArt: cover,
            duration: duration, position: position, isPlaying: isPlaying
        )
    }

    private func wait(for what: Comment, until isDone: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !isDone() {
            try #require(ContinuousClock.now < deadline, what)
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
        #expect(center.offered == .all)
    }

    @Test func `the clock stands still while paused`() {
        controls.show(info(isPlaying: false))
        #expect(center.last[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 0)
        #expect(center.elapsed == 10)
        #expect(center.isPlaying == false)
    }

    @Test func `a live stream has no length and offers no seeking`() {
        controls.show(info(duration: nil))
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
}
