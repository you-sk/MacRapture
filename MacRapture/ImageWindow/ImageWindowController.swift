import AppKit

enum ImageWindowPlacement {
    static func contentRect(for selection: CGRect, visibleFrames: [CGRect], titlebarHeight: CGFloat) -> CGRect {
        guard let screen = visibleFrames.max(by: { overlap(selection, $0) < overlap(selection, $1) }) else {
            return selection
        }
        let factor = min(1, screen.width / selection.width,
                         max(1, screen.height - titlebarHeight) / selection.height)
        let size = CGSize(width: max(1, selection.width * factor), height: max(1, selection.height * factor))
        // Anchor the image's top-left corner to the selected area. Move only as
        // needed to keep the image and standard title bar inside the display.
        let x = max(screen.minX, min(selection.minX, screen.maxX - size.width))
        let y = max(screen.minY, min(selection.maxY - size.height,
                                     screen.maxY - titlebarHeight - size.height))
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }
}

final class ImageWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    let captured: CapturedImage
    var onNewCapture: (() -> Void)?
    var onClose: (() -> Void)?
    init(captured: CapturedImage, number: Int) {
        self.captured = captured
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let visibleFrames = NSScreen.screens.map(\.visibleFrame)
        let fallback = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1000, height: 700)
        let sourceRect = captured.sourceRect ?? CGRect(
            x: fallback.midX - captured.pointSize.width / 2,
            y: fallback.midY - captured.pointSize.height / 2,
            width: captured.pointSize.width, height: captured.pointSize.height)
        let reference = CGRect(x: 0, y: 0, width: 100, height: 100)
        let titlebarHeight = NSWindow.frameRect(forContentRect: reference, styleMask: style).height - reference.height
        let contentRect = ImageWindowPlacement.contentRect(for: sourceRect,
            visibleFrames: visibleFrames.isEmpty ? [fallback] : visibleFrames, titlebarHeight: titlebarHeight)
        let window = NSWindow(contentRect: contentRect, styleMask: style, backing: .buffered, defer: false)
        window.tabbingMode = .disallowed
        window.title = String(format: "Capture %03d",number)
        window.isReleasedWhenClosed = false; window.isRestorable = false
        window.contentAspectRatio = captured.pointSize
        window.contentMinSize = CGSize(width: min(80,contentRect.width),height: min(80,contentRect.height))
        super.init(window: window)
        shouldCascadeWindows = false
        window.contentView = ImageView(image: captured.image)
        window.delegate = self
        window.setFrame(window.frameRect(forContentRect: contentRect), display: false)
        window.makeFirstResponder(window.contentView)
    }
    @objc func copyImage(_ sender: Any?) { ClipboardService.copy(captured.image) }
    func adjustOpacity(by delta: CGFloat, precise: Bool) {
        guard let window, delta.isFinite, delta != 0 else { return }
        // Wheel deltas are in lines; precise trackpad deltas are in points.
        let sensitivity: CGFloat = precise ? 0.004 : 0.05
        window.alphaValue = min(1, max(0.2, window.alphaValue + delta * sensitivity))
    }
    @objc func saveImage(_ sender: Any?) {
        guard let window else { return }
        ImageSaveService.save(captured.image, title: window.title, window: window)
    }
    @objc func newCapture(_ sender: Any?) { onNewCapture?() }
    @objc func closeImage(_ sender: Any?) { window?.performClose(sender) }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { window?.attachedSheet == nil }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    func windowWillClose(_ notification: Notification) { onClose?(); onClose = nil }
}
