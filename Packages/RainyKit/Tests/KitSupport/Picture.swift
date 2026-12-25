import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture that is told from others by its width.
func picture(width: Int) -> CGImage? {
    CGContext(
        data: nil, width: width, height: width, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )?.makeImage()
}

/// What the listener wants to see where a cover is missing.
@MainActor
final class StandIn {
    /// Nil for no picture.
    var width: Int?

    init(width: Int?) { self.width = width }

    var picture: CGImage? { width.flatMap(KitSupport.picture) }
}

/// The same as a file.
func pictureFile(width: Int) -> Data? {
    let data = NSMutableData()
    guard let image = picture(width: width),
          let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(file, image, nil)
    return CGImageDestinationFinalize(file) ? data as Data : nil
}
