import Foundation

struct SelectionStateMachine {
    enum Phase: Equatable { case idle, pressing, awaitingSecondClick, finished, cancelled }
    private(set) var phase: Phase = .idle
    private(set) var anchor: CGPoint?
    private(set) var current: CGPoint?
    private var maximumTravel: CGFloat = 0
    let dragThreshold: CGFloat = 4
    let minimumSide: CGFloat = 2
    var rectangle: CGRect? {
        guard let a = anchor, let b = current else { return nil }
        return CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(a.x-b.x), height: abs(a.y-b.y))
    }
    mutating func mouseDown(at point: CGPoint) -> CGRect? {
        if phase == .awaitingSecondClick { current = point; return finish() }
        guard phase == .idle else { return nil }
        anchor = point; current = point; maximumTravel = 0; phase = .pressing
        return nil
    }
    mutating func move(to point: CGPoint) {
        guard phase == .pressing || phase == .awaitingSecondClick else { return }
        current = point
        if let a = anchor { maximumTravel = max(maximumTravel, hypot(point.x-a.x, point.y-a.y)) }
    }
    mutating func mouseUp(at point: CGPoint) -> CGRect? {
        guard phase == .pressing else { return nil }
        move(to: point)
        if maximumTravel >= dragThreshold { return finish() }
        phase = .awaitingSecondClick; return nil
    }
    mutating func cancel() { phase = .cancelled; anchor = nil; current = nil }
    private mutating func finish() -> CGRect? {
        guard let rect = rectangle, rect.width >= minimumSide, rect.height >= minimumSide else {
            self = SelectionStateMachine(); return nil
        }
        phase = .finished; return rect
    }
}

struct CaptureGeometry {
    static func outputScale(for rect: CGRect, frames: [(CGRect, CGFloat)]) -> CGFloat {
        frames.filter { $0.0.intersects(rect) }.map { $0.1 }.max() ?? 1
    }
    static func pixelSize(for rect: CGRect, scale: CGFloat) -> CGSize {
        CGSize(width: ceil(rect.width * scale), height: ceil(rect.height * scale))
    }
    // CGImage crops use top-left pixels, while the global AppKit desktop uses bottom-left points.
    static func pixelRect(for rect: CGRect, display: CGRect, pixelSize: CGSize) -> CGRect {
        let intersection = rect.intersection(display)
        guard !intersection.isNull else { return .zero }
        let sx = pixelSize.width / display.width, sy = pixelSize.height / display.height
        let left = floor((intersection.minX-display.minX)*sx)
        let top = floor((display.maxY-intersection.maxY)*sy)
        return CGRect(x: left, y: top,
                      width: ceil((intersection.maxX-display.minX)*sx)-left,
                      height: ceil((display.maxY-intersection.minY)*sy)-top)
    }
}
