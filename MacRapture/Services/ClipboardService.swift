import AppKit

@MainActor
enum ClipboardService {
    static func copy(_ image: CGImage, to pasteboard: NSPasteboard = .general) {
        let representation = NSBitmapImageRep(cgImage: image)
        guard let png = representation.representation(using: .png, properties: [:]),
              let tiff = representation.tiffRepresentation else { return }
        let item = NSPasteboardItem()
        item.setData(png, forType: .png); item.setData(tiff, forType: .tiff)
        pasteboard.clearContents(); pasteboard.writeObjects([item])
    }
}
