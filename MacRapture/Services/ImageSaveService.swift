import AppKit
import UniformTypeIdentifiers

enum ImageSaveService {
    static func pngData(_ image: CGImage) throws -> Data {
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw CaptureError.allocation }
        return data
    }
    @MainActor static func save(_ image: CGImage, title: String, window: NSWindow) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = title + ".png"
        panel.canCreateDirectories = true
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do { try pngData(image).write(to: url, options: .atomic) }
            catch {
                let alert = NSAlert(error: error)
                alert.beginSheetModal(for: window)
            }
        }
    }
}
