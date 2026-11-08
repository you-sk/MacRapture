import AppKit

final class ImageView: NSView {
    let original: CGImage
    init(image: CGImage) { original = image; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    override var acceptsFirstResponder: Bool { true }
    override func scrollWheel(with event: NSEvent) {
        // A two-finger trackpad scroll arrives through the same responder method.
        // Ignore inertial scrolling so opacity stops changing when fingers lift.
        guard event.momentumPhase.isEmpty else { return }
        (window?.windowController as? ImageWindowController)?.adjustOpacity(
            by: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas)
    }
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if event.charactersIgnoringModifiers?.lowercased() == "c", modifiers == .control || modifiers == .command {
            (window?.windowController as? ImageWindowController)?.copyImage(nil)
        } else { super.keyDown(with: event) }
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let controller = window?.windowController as? ImageWindowController else { return nil }
        window?.makeKeyAndOrderFront(nil); window?.makeFirstResponder(self)
        let menu = NSMenu()
        for (title, action, key) in [
            ("新規キャプチャ", #selector(ImageWindowController.newCapture(_:)), "n"),
            ("画像をコピー", #selector(ImageWindowController.copyImage(_:)), "c"),
            ("名前を付けて保存…", #selector(ImageWindowController.saveImage(_:)), "s")
        ] {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key); item.target = controller
        }
        menu.addItem(.separator())
        let close = menu.addItem(withTitle: "ウィンドウを閉じる", action: #selector(ImageWindowController.closeImage(_:)), keyEquivalent: "w"); close.target = controller
        return menu
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill(); bounds.fill()
        let image = NSImage(cgImage: original, size: CGSize(width: original.width, height: original.height))
        let factor = min(bounds.width/image.size.width, bounds.height/image.size.height)
        let size = CGSize(width: image.size.width*factor,height: image.size.height*factor)
        image.draw(in: CGRect(x: (bounds.width-size.width)/2,y: (bounds.height-size.height)/2,width: size.width,height: size.height))
    }
}
