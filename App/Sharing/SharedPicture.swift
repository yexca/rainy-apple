import CoreGraphics
import CoreTransferable
import Foundation
import ImageIO
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

/// A picture on its way out of the app.
nonisolated struct SharedPicture: Transferable {
    let image: CGImage
    let title: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { try $0.png() }
            .suggestedFileName { $0.fileName }
    }

    /// Without what separates folders.
    private var fileName: String {
        title.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-") + ".png"
    }

    private func png() throws -> Data {
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(file, image, nil)
        guard CGImageDestinationFinalize(file) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }

    #if os(macOS)
    func copy() {
        guard let png = try? png() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
    }
    #endif
}
