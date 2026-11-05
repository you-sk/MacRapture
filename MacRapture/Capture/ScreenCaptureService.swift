import AppKit
import ScreenCaptureKit

struct DisplaySnapshot {
    let frame: CGRect
    let image: CGImage
    var scale: CGFloat { CGFloat(image.width) / frame.width }
}
struct CapturedImage {
    let image: CGImage
    let pointSize: CGSize
    let sourceRect: CGRect?

    init(image: CGImage, pointSize: CGSize, sourceRect: CGRect? = nil) {
        self.image = image
        self.pointSize = pointSize
        self.sourceRect = sourceRect
    }
}
enum CaptureError: LocalizedError {
    case noDisplays, allocation, displayChanged
    var errorDescription: String? {
        switch self {
        case .noDisplays: return "画面を取得できませんでした。画面収録の権限を確認してください。"
        case .allocation: return "選択範囲の画像を作成できませんでした。範囲を小さくして再試行してください。"
        case .displayChanged: return "ディスプレイ構成が変更されました。もう一度キャプチャしてください。"
        }
    }
}
private struct ScreenLayout: Equatable {
    let id: CGDirectDisplayID
    let frame: CGRect
    let scale: CGFloat
    @MainActor static func current() -> [ScreenLayout] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return ScreenLayout(id: number.uint32Value, frame: screen.frame, scale: screen.backingScaleFactor)
        }
    }
}

@MainActor
final class ScreenCaptureService {
    func capture() async throws -> [DisplaySnapshot] {
        let originalScreens = ScreenLayout.current()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var snapshots: [DisplaySnapshot] = []
        for screen in originalScreens {
            guard let display = content.displays.first(where: { $0.displayID == screen.id }) else { throw CaptureError.noDisplays }
            let config = SCStreamConfiguration()
            config.width = Int((screen.frame.width * screen.scale).rounded())
            config.height = Int((screen.frame.height * screen.scale).rounded())
            config.showsCursor = false
            config.pixelFormat = kCVPixelFormatType_32BGRA
            // Existing captures stay in the frozen desktop. Selection overlays are
            // created only after all screenshots have completed.
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            snapshots.append(DisplaySnapshot(frame: screen.frame, image: image))
        }
        guard !snapshots.isEmpty else { throw CaptureError.noDisplays }
        guard originalScreens == ScreenLayout.current() else { throw CaptureError.displayChanged }
        return snapshots
    }
    static func compose(_ rect: CGRect, from snapshots: [DisplaySnapshot]) throws -> CapturedImage {
        let scale = CaptureGeometry.outputScale(for: rect, frames: snapshots.map { ($0.frame, $0.scale) })
        let size = CaptureGeometry.pixelSize(for: rect, scale: scale)
        // Keep allocations bounded; no temporary files or disk-backed image caches.
        guard size.width > 0, size.height > 0, size.width * size.height <= 100_000_000,
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { throw CaptureError.allocation }
        context.setFillColor(NSColor.black.cgColor); context.fill(CGRect(origin: .zero, size: size))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -rect.minX, y: -rect.minY)
        context.interpolationQuality = .high
        for snapshot in snapshots where snapshot.frame.intersects(rect) {
            context.draw(snapshot.image, in: snapshot.frame)
        }
        guard let image = context.makeImage() else { throw CaptureError.allocation }
        return CapturedImage(image: image, pointSize: rect.size, sourceRect: rect)
    }
}
