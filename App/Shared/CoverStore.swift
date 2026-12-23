import CoreGraphics
import Foundation
import ImageIO
import Observation
import RainyAPI

/// Decoded covers, so that a list that scrolls back shows them at once. The files themselves are cached by the client.
@Observable
final class CoverStore {
    @ObservationIgnored private let images = NSCache<NSString, CGImage>()

    init() { images.totalCostLimit = 64 << 20 }

    func image(_ cover: String, pixels: Int) -> CGImage? { images.object(forKey: key(cover, pixels)) }

    func load(_ cover: String, pixels: Int, from client: APIClient) async -> CGImage? {
        if let image = image(cover, pixels: pixels) { return image }
        guard let data = try? await client.cover(cover, size: pixels),
              let image = await Self.decode(data, pixels: pixels)
        else { return nil }
        images.setObject(image, forKey: key(cover, pixels), cost: image.bytesPerRow * image.height)
        return image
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
