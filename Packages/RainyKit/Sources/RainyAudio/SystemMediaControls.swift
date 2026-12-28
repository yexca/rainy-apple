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
    public typealias Picture = CGImage
    /// Gives the picture that stands in for a missing cover. Nil to show none.
    public typealias Placeholder = @MainActor (QueueEntry) -> Picture?

    public var onCommand: (@MainActor (RemoteCommand) -> Void)? {
        get { center.onCommand }
        set { center.onCommand = newValue }
    }

    private static let coverSize = 1024

    private let center: any MediaCenter
    private let loadCover: CoverLoader
    private let placeholder: Placeholder
    private var shown: (info: NowPlayingInfo, since: ContinuousClock.Instant)?
    private var cover: (id: String, artwork: MPMediaItemArtwork)?
    private var loading: (id: String, task: Task<Void, Never>)?
    /// The cover that could not be loaded the last time. It stays while it is tried again, so nothing flickers.
    private var missing: String?
    /// What stands in for a cover. The system gets the same object as long as the same entry plays.
    private var standIn: (entry: QueueEntry, artwork: MPMediaItemArtwork?)?

    public convenience init(loadCover: @escaping CoverLoader, placeholder: @escaping Placeholder) {
        self.init(center: SystemMediaCenter(), loadCover: loadCover, placeholder: placeholder)
    }

    init(
        center: any MediaCenter, loadCover: @escaping CoverLoader, placeholder: @escaping Placeholder = { _ in nil }
    ) {
        self.center = center
        self.loadCover = loadCover
        self.placeholder = placeholder
    }

    isolated deinit {
        // What is shown may be another account's by now.
        if shown != nil { show(nil) }
    }

    public func show(_ info: NowPlayingInfo?) {
        shown = info.map { ($0, .now) }
        findCover(info?.coverArt ?? "")
        publish()
        center.offer(Self.commands(for: info))
    }

    private static func commands(for info: NowPlayingInfo?) -> OfferedCommands {
        guard let info else { return .none }
        guard info.duration != nil else { return .live }
        return info.entry.isEpisode ? .episode : .song
    }

    /// What stands in for missing covers is something else now, or nothing.
    public func placeholdersChanged() {
        standIn = nil
        if shown != nil { publish() }
    }

    private func publish() {
        guard let (info, since) = shown else { return center.publish(nil, isPlaying: false) }
        // The system counts on from the moment of publishing, and a cover can arrive long after `show`.
        let position = info.position + (info.isPlaying ? (ContinuousClock.now - since) / .seconds(1) * info.rate : 0)
        var entry: [String: Any] = [
            MPMediaItemPropertyTitle: info.title,
            MPMediaItemPropertyArtist: info.artist,
            MPMediaItemPropertyAlbumTitle: info.album,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: info.isPlaying ? info.rate : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: info.rate,
            MPNowPlayingInfoPropertyIsLiveStream: info.duration == nil,
        ]
        entry[MPMediaItemPropertyPlaybackDuration] = info.duration
        entry[MPMediaItemPropertyArtwork] = artwork(of: info.entry)
        center.publish(entry, isPlaying: info.isPlaying)
    }

    /// Nil also while the cover is on its way: what stands in for it would only flash.
    private func artwork(of entry: QueueEntry) -> MPMediaItemArtwork? {
        if let cover, cover.id == entry.coverArt { return cover.artwork }
        guard entry.coverArt.isEmpty || entry.coverArt == missing else { return nil }
        if standIn?.entry != entry { standIn = (entry, placeholder(entry).map(Self.artwork)) }
        return standIn?.artwork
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
            self.missing = artwork == nil ? id : nil
            if let artwork { self.cover = (id, artwork) }
            self.publish()
        })
    }

    /// The handler inside is called on any thread, so it is made outside the main actor.
    @concurrent
    private static func artwork(from loadCover: CoverLoader, _ id: String) async -> sending MPMediaItemArtwork? {
        guard let data = await loadCover(id, coverSize), let image = PlatformImage(data: data) else { return nil }
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    /// Likewise.
    private nonisolated static func artwork(of picture: Picture) -> MPMediaItemArtwork {
        let size = CGSize(width: picture.width, height: picture.height)
        return MPMediaItemArtwork(boundsSize: size) { _ in
            #if os(macOS)
            NSImage(cgImage: picture, size: size)
            #else
            UIImage(cgImage: picture)
            #endif
        }
    }
}

#if os(macOS)
private typealias PlatformImage = NSImage
#else
private typealias PlatformImage = UIImage
#endif
