import MediaPlayer
import RainyPlayer
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Shows what plays on the lock screen and wherever else the system does, and passes its commands on.
@MainActor
public final class SystemMediaControls: MediaControls {
    /// Gets the picture for a cover id, with this many pixels on the longer side. Nil when there is none to be had.
    public typealias CoverLoader = @Sendable (_ coverArt: String, _ size: Int) async -> Data?

    public var onCommand: (@MainActor (RemoteCommand) -> Void)? {
        get { center.onCommand }
        set { center.onCommand = newValue }
    }

    private static let coverSize = 1024

    private let center: any MediaCenter
    private let loadCover: CoverLoader
    private var shown: (info: NowPlayingInfo, since: ContinuousClock.Instant)?
    private var cover: (id: String, artwork: MPMediaItemArtwork)?
    private var loading: (id: String, task: Task<Void, Never>)?

    public convenience init(loadCover: @escaping CoverLoader) {
        self.init(center: SystemMediaCenter(), loadCover: loadCover)
    }

    init(center: any MediaCenter, loadCover: @escaping CoverLoader) {
        self.center = center
        self.loadCover = loadCover
    }

    isolated deinit {
        // What is shown may be another account's by now.
        if shown != nil { show(nil) }
    }

    public func show(_ info: NowPlayingInfo?) {
        shown = info.map { ($0, .now) }
        findCover(info?.coverArt ?? "")
        publish()
        center.offer(info == nil ? .none : info?.duration == nil ? .live : .all)
    }

    private func publish() {
        guard let (info, since) = shown else { return center.publish(nil, isPlaying: false) }
        // The system counts on from the moment of publishing, and a cover can arrive long after `show`.
        let position = info.position + (info.isPlaying ? (ContinuousClock.now - since) / .seconds(1) : 0)
        var entry: [String: Any] = [
            MPMediaItemPropertyTitle: info.title,
            MPMediaItemPropertyArtist: info.artist,
            MPMediaItemPropertyAlbumTitle: info.album,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: info.isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyIsLiveStream: info.duration == nil,
        ]
        entry[MPMediaItemPropertyPlaybackDuration] = info.duration
        if let cover, cover.id == info.coverArt { entry[MPMediaItemPropertyArtwork] = cover.artwork }
        center.publish(entry, isPlaying: info.isPlaying)
    }

    private func findCover(_ id: String) {
        guard loading?.id != id else { return }
        loading?.task.cancel()
        loading = nil
        guard !id.isEmpty, cover?.id != id else { return }
        loading = (id, Task { [weak self, loadCover] in
            let artwork = await Self.artwork(from: loadCover, id)
            guard !Task.isCancelled, let self else { return }
            // Without a picture, the next `show` tries again.
            self.loading = nil
            guard let artwork else { return }
            self.cover = (id, artwork)
            self.publish()
        })
    }

    /// The handler inside is called on any thread, so it is made outside the main actor.
    @concurrent
    private static func artwork(from loadCover: CoverLoader, _ id: String) async -> sending MPMediaItemArtwork? {
        guard let data = await loadCover(id, coverSize), let image = PlatformImage(data: data) else { return nil }
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}

#if os(macOS)
private typealias PlatformImage = NSImage
#else
private typealias PlatformImage = UIImage
#endif
