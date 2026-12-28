import AVFoundation
import Observation
import RainyPlayer

/// A request and the player item that serves it.
@MainActor
final class Load {
    enum Event {
        case ended
        case failed(EngineFailure)
        /// More of the sound has arrived.
        case received
    }

    var request: LoadRequest
    let item: AVPlayerItem
    /// File time at which the item's own time starts: not 0 for a transcode that starts inside the file.
    let origin: TimeInterval
    var gain: Ramp

    /// Where the sound starts, or goes on after a seek.
    private(set) var start: TimeInterval
    /// Whether sound ran since the load or the last seek. Before that the item's clock does not tell the position.
    var isSettled = false
    /// Whether the load was ever heard. A wait before that is loading, not a stall.
    var wasHeard = false
    /// Counts seeks, so that only the answer to the last one matters.
    private(set) var seeks = 0
    var isSeeking = false
    /// The item is of no use any more; playback goes on with a new one from `start`.
    var needsNewItem = false
    /// The queue player moved here by itself.
    var tookOver = false

    private var watching: [Task<Void, Never>] = []

    init(_ request: LoadRequest, asset: AVURLAsset, origin: TimeInterval, start: TimeInterval) {
        self.request = request
        self.origin = origin
        self.start = start
        item = AVPlayerItem(asset: asset)
        gain = Ramp(request.gain)
        stop(at: request.end)
        if start > origin {
            item.seek(to: itemTime(start), toleranceBefore: .zero, toleranceAfter: .zero, completionHandler: nil)
        }
    }

    deinit {
        for task in watching { task.cancel() }
    }

    /// File time.
    var position: TimeInterval {
        // On iOS an item that waits for data after a seek does not answer, and blocks the thread that asks.
        guard isSettled else { return start }
        let time = item.currentTime().seconds
        return time.isFinite ? origin + max(time, 0) : start
    }

    /// File time at which the item ended. Its clock runs on past the sound while the machine stalls.
    var endPosition: TimeInterval {
        // Only a source with ranges has a duration. What has arrived is known up to half a second late.
        let sound = item.duration.isNumeric ? item.duration : item.loadedTimeRanges.map(\.timeRangeValue.end).max()
        let ends = [sound, item.forwardPlaybackEndTime].compactMap(\.self).filter(\.isNumeric)
        return min(position, ends.min().map { origin + $0.seconds } ?? .infinity)
    }

    /// Makes the item end at a file time; nil for the end of the file. One that is already past it ends at once.
    func stop(at end: TimeInterval?) {
        item.forwardPlaybackEndTime = end.map(itemTime) ?? .invalid
    }

    func itemTime(_ fileTime: TimeInterval) -> CMTime {
        CMTime(seconds: fileTime - origin, preferredTimescale: 90_000)
    }

    func isBuffered(at fileTime: TimeInterval) -> Bool {
        item.loadedTimeRanges.contains { $0.timeRangeValue.containsTime(itemTime(fileTime)) }
    }

    /// The position is `time` from now on, wherever the item still is.
    func jump(to time: TimeInterval) {
        start = time
        isSettled = false
        isSeeking = false
        seeks += 1
    }

    /// Reports what happens to the item until the load is released.
    func watch(_ report: @escaping @MainActor (Load, Event) -> Void) {
        let item = item
        // The queue player drops a failed item, so this cannot be left to watching its current one.
        watch(Observations { item.status == .failed }) { load, failed in
            if failed { report(load, .failed(EngineFailure(item.error))) }
        }
        var buffered = 0.0
        let lengths = Observations { item.loadedTimeRanges.reduce(0) { $0 + $1.timeRangeValue.duration.seconds } }
        watch(lengths) { load, now in
            // A seek empties the buffer.
            if now > buffered { report(load, .received) }
            buffered = now
        }
        let center = NotificationCenter.default
        watch(center.notifications(named: AVPlayerItem.didPlayToEndTimeNotification, object: item).map { _ in }) {
            load, _ in report(load, .ended)
        }
        let failures = center.notifications(named: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
        watch(failures.map { EngineFailure($0.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? any Error) }) {
            load, failure in report(load, .failed(failure))
        }
    }

    private func watch<S: AsyncSequence>(
        _ events: sending S,
        _ handle: @escaping @MainActor (Load, S.Element) -> Void
    ) where S.Failure == Never, S.Element: Sendable {
        watching.append(Task { [weak self] in
            for await event in events {
                guard let self, !Task.isCancelled else { return }
                handle(self, event)
            }
        })
    }
}
