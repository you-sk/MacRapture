import AppKit

final class SelectionSession {
    var state = SelectionStateMachine()
    var onChange: (() -> Void)?
}

final class SelectionView: NSView {
    let snapshots: [DisplaySnapshot]
    let desktop: CGRect
    let session: SelectionSession
    var onFinish: ((CGRect?) -> Void)?
    private var tracking: NSTrackingArea?
    override var acceptsFirstResponder: Bool { true }
    init(snapshots: [DisplaySnapshot], desktop: CGRect, session: SelectionSession) {
        self.snapshots = snapshots; self.desktop = desktop; self.session = session
        super.init(frame: CGRect(origin: .zero, size: desktop.size))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseMoved, .inVisibleRect, .cursorUpdate], owner: self)
        addTrackingArea(area); tracking = area
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    private var pointer: CGPoint { NSEvent.mouseLocation }
    private func local(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: -desktop.minX, dy: -desktop.minY) }
    override func draw(_ dirtyRect: NSRect) {
        for snapshot in snapshots {
            NSImage(cgImage: snapshot.image, size: snapshot.frame.size).draw(in: local(snapshot.frame))
        }
        NSColor.black.withAlphaComponent(0.28).setFill(); bounds.fill()
        guard let selection = session.state.rectangle, !selection.isEmpty else { return }
        let rect = local(selection)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()
        for snapshot in snapshots {
            NSImage(cgImage: snapshot.image, size: snapshot.frame.size).draw(in: local(snapshot.frame))
        }
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.setStroke(); let path = NSBezierPath(rect: rect); path.lineWidth = 1; path.stroke()
        let scale = CaptureGeometry.outputScale(for: selection, frames: snapshots.map { ($0.frame,$0.scale) })
        let pixels = CaptureGeometry.pixelSize(for: selection, scale: scale)
        let text = "\(Int(pixels.width)) × \(Int(pixels.height)) px" as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white]
        let size = text.size(withAttributes: attributes)
        let mouse = convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
        let label = CGRect(x: max(4,min(mouse.x+14,bounds.width-size.width-16)), y: max(4,min(mouse.y+18,bounds.height-size.height-12)), width: size.width+12,height: size.height+8)
        NSColor.black.withAlphaComponent(0.8).setFill(); NSBezierPath(roundedRect: label, xRadius: 4,yRadius: 4).fill()
        text.draw(at: CGPoint(x: label.minX+6,y: label.minY+4), withAttributes: attributes)
    }
    override func mouseDown(with event: NSEvent) { complete(session.state.mouseDown(at: pointer)) }
    override func mouseDragged(with event: NSEvent) { session.state.move(to: pointer); session.onChange?() }
    override func mouseMoved(with event: NSEvent) { session.state.move(to: pointer); session.onChange?() }
    override func mouseUp(with event: NSEvent) { complete(session.state.mouseUp(at: pointer)) }
    private func complete(_ rectangle: CGRect?) { session.onChange?(); if let rectangle { onFinish?(rectangle) } }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { session.state.cancel(); onFinish?(nil) }
        // Swallow other keys while selecting; application-wide Command+Q remains in the menu.
    }
}
