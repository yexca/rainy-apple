import CoreGraphics
import Foundation
import ImageIO
import Observation
import RainyAPI
import RainyKit

/// Decoded covers, so that a list that scrolls back shows them at once. The session finds the files themselves.
@Observable
final class CoverStore {
    /// The pixels on each side that views ask for.
    static let sizes = [128, 256, 512, 1024]

    @ObservationIgnored private let images = NSCache<NSString, CGImage>()
    /// The latest request for each cover, in whatever size.
    @ObservationIgnored private var loading: [String: Task<CGImage?, Never>] = [:]

    /// What could not be loaded the last time.
    @ObservationIgnored private var missing: Set<String> = []

    init() { images.totalCostLimit = 64 << 20 }

    func image(_ cover: String, pixels: Int) -> CGImage? { images.object(forKey: key(cover, pixels)) }

    /// Whether it is known that there is nothing to show. A row that comes back to the screen asks for the cover once
    /// more, and until then looks as it did before.
    func isMissing(_ cover: String) -> Bool { cover.isEmpty || missing.contains(cover) }

    func load(_ cover: String, pixels: Int, from session: AccountSession) async -> CGImage? {
        if let image = image(cover, pixels: pixels) { return image }
        let task = Task { await fetch(cover, pixels: pixels, from: session) }
        loading[cover] = task
        defer { if loading[cover] == task { loading[cover] = nil } }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    /// The cover in any size, for its colors. What a view shows or loads will do, so this seldom sends a request.
    func anySize(of cover: String, from session: AccountSession) async -> CGImage? {
        // The view that shows the cover may ask for it in this same moment.
        await Task.yield()
        if let image = Self.sizes.lazy.compactMap({ self.image(cover, pixels: $0) }).first { return image }
        if let task = loading[cover] {
            let image = await task.value
            // The view may have gone, and its request with it.
            if image != nil || !task.isCancelled { return image }
        }
        return await load(cover, pixels: Self.sizes[0], from: session)
    }

    private func fetch(_ cover: String, pixels: Int, from session: AccountSession) async -> CGImage? {
        do {
            let data = try await session.cover(cover, size: pixels)
            if let image = await Self.decode(data, pixels: pixels) {
                images.setObject(image, forKey: key(cover, pixels), cost: image.bytesPerRow * image.height)
                missing.remove(cover)
                return image
            }
        } catch .canceled {
            // The row left the screen first. That says nothing about the cover.
            return nil
        } catch {}
        missing.insert(cover)
        return nil
    }

    private func key(_ cover: String, _ pixels: Int) -> NSString { "\(pixels) \(cover)" as NSString }

    @concurrent
    private nonisolated static func decode(_ data: Data, pixels: Int) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // Decodes here instead of on the main thread when the picture is drawn.
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ] as CFDictionary)
    }
}
