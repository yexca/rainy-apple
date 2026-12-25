import CoreGraphics
import RainyScreens

extension CoverSeeds {
    /// Looks at a picture, but not on the main thread.
    @concurrent
    nonisolated static func seeds(of image: CGImage) async -> CoverSeeds? {
        let side = 48
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return isDrawn ? CoverSeeds(pixels: pixels, width: side) : nil
    }
}

extension Account {
    /// The colors of a cover, looked at once. nil when there is no picture.
    func seeds(of cover: String, in covers: CoverStore) async -> CoverSeeds? {
        await coverSeeds.seeds(of: cover) { [client = session.client] in
            guard let image = await covers.anySize(of: cover, from: client) else { return nil }
            return await CoverSeeds.seeds(of: image)
        }
    }
}
