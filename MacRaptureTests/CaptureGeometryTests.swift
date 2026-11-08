import XCTest
import AppKit
@testable import MacRapture

@MainActor
final class CaptureGeometryTests: XCTestCase {
    private func image(width: Int, height: Int, top: NSColor, bottom: NSColor) -> CGImage {
        let context = CGContext(data: nil,width: width,height: height,bitsPerComponent: 8,bytesPerRow: 0,space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(bottom.usingColorSpace(.sRGB)!.cgColor); context.fill(CGRect(x: 0,y: 0,width: width,height: height/2))
        context.setFillColor(top.usingColorSpace(.sRGB)!.cgColor); context.fill(CGRect(x: 0,y: height/2,width: width,height: height-height/2))
        return context.makeImage()!
    }
    private func assertColor(_ image: CGImage, x: Int, y: Int, red: CGFloat, green: CGFloat, blue: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        // Read the compositor's explicit RGBA/sRGB bytes. NSBitmapImageRep.colorAt
        // labels these calibrated RGB on some systems, adding a display-dependent conversion.
        let data = image.dataProvider!.data! as Data
        let offset = y * image.bytesPerRow + x * 4
        XCTAssertEqual(CGFloat(data[offset])/255,red,accuracy: 0.01,file: file,line: line)
        XCTAssertEqual(CGFloat(data[offset+1])/255,green,accuracy: 0.01,file: file,line: line)
        XCTAssertEqual(CGFloat(data[offset+2])/255,blue,accuracy: 0.01,file: file,line: line)
    }
    func testTopLeftPixelMappingAtRetinaAndNegativeOrigin() {
        let display = CGRect(x: -200,y: -100,width: 200,height: 100)
        XCTAssertEqual(CaptureGeometry.pixelRect(for: CGRect(x: -190,y: -20,width: 30,height: 10),display: display,pixelSize: CGSize(width: 400,height: 200)), CGRect(x: 20,y: 20,width: 60,height: 20))
    }
    func testFractionalPixelEdgesRoundOutward() {
        XCTAssertEqual(CaptureGeometry.pixelRect(for: CGRect(x: 0.25,y: 0.25,width: 1,height: 1),display: CGRect(x: 0,y: 0,width: 10,height: 10),pixelSize: CGSize(width: 20,height: 20)), CGRect(x: 0,y: 17,width: 3,height: 3))
    }
    func testCompositionOrientationAndCrop() throws {
        let snapshot = DisplaySnapshot(frame: CGRect(x: -10,y: -10,width: 10,height: 10),image: image(width: 20,height: 20,top: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1),bottom: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)))
        let result = try ScreenCaptureService.compose(CGRect(x: -8,y: -8,width: 4,height: 6),from: [snapshot])
        XCTAssertEqual(result.image.width,8); XCTAssertEqual(result.image.height,12)
        XCTAssertEqual(result.sourceRect, CGRect(x: -8,y: -8,width: 4,height: 6))
        assertColor(result.image,x: 2,y: 1,red: 1,green: 0,blue: 0)
        assertColor(result.image,x: 2,y: 10,red: 0,green: 0,blue: 1)
    }
    func testMixedScaleSpanningComposition() throws {
        let left = DisplaySnapshot(frame: CGRect(x: -10,y: 0,width: 10,height: 10),image: image(width: 10,height: 10,top: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1),bottom: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)))
        let right = DisplaySnapshot(frame: CGRect(x: 0,y: 0,width: 10,height: 10),image: image(width: 20,height: 20,top: NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1),bottom: NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)))
        let result = try ScreenCaptureService.compose(CGRect(x: -5,y: 0,width: 10,height: 10),from: [left,right])
        XCTAssertEqual(result.image.width,20); XCTAssertEqual(result.image.height,20)
        assertColor(result.image,x: 2,y: 5,red: 1,green: 0,blue: 0)
        assertColor(result.image,x: 17,y: 5,red: 0,green: 1,blue: 0)
    }
    func testDisplayGapIsBlackAndOnlyIntersectingScaleCounts() throws {
        let snapshot = DisplaySnapshot(frame: CGRect(x: 0,y: 0,width: 10,height: 10),image: image(width: 10,height: 10,top: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1),bottom: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)))
        let other = DisplaySnapshot(frame: CGRect(x: 30,y: 0,width: 10,height: 10),image: image(width: 20,height: 20,top: NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1),bottom: NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)))
        let result = try ScreenCaptureService.compose(CGRect(x: 0,y: 0,width: 20,height: 10),from: [snapshot,other])
        XCTAssertEqual(result.image.width,20)
        assertColor(result.image,x: 15,y: 5,red: 0,green: 0,blue: 0)
    }
    func testAllocationLimitFailsGracefully() {
        XCTAssertThrowsError(try ScreenCaptureService.compose(CGRect(x: 0,y: 0,width: 100_001,height: 100_001),from: []))
    }
    func testPNGAndClipboardKeepOriginalResolution() throws {
        let original = image(width: 80,height: 60,top: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1),bottom: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        let data = try ImageSaveService.pngData(original)
        let decoded = NSBitmapImageRep(data: data)!
        XCTAssertEqual(decoded.pixelsWide,80); XCTAssertEqual(decoded.pixelsHigh,60)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        ClipboardService.copy(original,to: pasteboard)
        XCTAssertNotNil(pasteboard.data(forType: .tiff))
        let pasted = NSBitmapImageRep(data: pasteboard.data(forType: .png)!)!
        XCTAssertEqual(pasted.pixelsWide,80); XCTAssertEqual(pasted.pixelsHigh,60)
        XCTAssertNil(pasteboard.string(forType: .fileURL))
    }
    func testIndependentWindowsAndCloseCallback() {
        let captured = CapturedImage(image: image(width: 80,height: 60,top: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1),bottom: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)),pointSize: CGSize(width: 40,height: 30))
        let coordinator = CaptureCoordinator()
        weak var released: ImageWindowController?
        autoreleasepool {
            coordinator.showImage(captured); coordinator.showImage(captured)
            XCTAssertEqual(coordinator.imageWindows.count,2)
            let first = coordinator.imageWindows.values.first!
            released = first
            let second = coordinator.imageWindows.values.first { $0 !== first }!
            XCTAssertFalse(first.window === second.window)
            XCTAssertEqual(first.window?.tabbingMode, .disallowed)
            XCTAssertEqual(second.window?.tabbingMode, .disallowed)
            XCTAssertNil(first.window?.tabbedWindows)
            first.window?.close()
            XCTAssertEqual(coordinator.imageWindows.count,1)
            XCTAssertTrue(second.window?.isVisible == true)
            XCTAssertEqual(second.captured.image.width,80)
        }
        // AppKit's close notifications may hold autoreleased references until the event drains.
        XCTAssertNil(released)
        coordinator.imageWindows.values.first?.window?.close()
        XCTAssertTrue(coordinator.imageWindows.isEmpty)
    }

    func testContextMenuTargetsClickedImage() throws {
        let captured = CapturedImage(image: image(width: 80,height: 60,top: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1),bottom: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)),pointSize: CGSize(width: 40,height: 30))
        let controller = ImageWindowController(captured: captured,number: 7)
        let window = try XCTUnwrap(controller.window)
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown,location: .zero,modifierFlags: [],timestamp: 0,windowNumber: window.windowNumber,context: nil,eventNumber: 1,clickCount: 1,pressure: 1))
        let view = try XCTUnwrap(window.contentView as? ImageView)
        let menu = try XCTUnwrap(view.menu(for: event))
        XCTAssertEqual(menu.items.count,5)
        XCTAssertEqual(menu.items.map(\.keyEquivalent),["n","c","s","","w"])
        for item in menu.items where !item.isSeparatorItem { XCTAssertTrue(item.target === controller) }
        XCTAssertTrue(menu.items[3].isSeparatorItem)
        window.close()
    }

    func testWindowPlacementPreservesCapturedArea() {
        let selected = CGRect(x: 300, y: 200, width: 400, height: 250)
        let actual = ImageWindowPlacement.contentRect(for: selected,
            visibleFrames: [CGRect(x: 0, y: 0, width: 1440, height: 875)], titlebarHeight: 28)
        XCTAssertEqual(actual, selected)
    }

    func testWindowPlacementUsesNegativeCoordinateDisplay() {
        let selected = CGRect(x: -1100, y: -300, width: 400, height: 250)
        let actual = ImageWindowPlacement.contentRect(for: selected,
            visibleFrames: [CGRect(x: 0, y: 0, width: 1440, height: 875),
                            CGRect(x: -1280, y: -400, width: 1280, height: 1000)], titlebarHeight: 28)
        XCTAssertEqual(actual, selected)
    }

    func testWindowPlacementKeepsTitlebarAccessibleAtTopEdge() {
        let actual = ImageWindowPlacement.contentRect(for: CGRect(x: 100, y: 500, width: 200, height: 200),
            visibleFrames: [CGRect(x: 0, y: 0, width: 1000, height: 700)], titlebarHeight: 28)
        XCTAssertEqual(actual, CGRect(x: 100, y: 472, width: 200, height: 200))
    }

    func testOversizedCaptureFitsScreenWithoutChangingAspectRatio() {
        let actual = ImageWindowPlacement.contentRect(for: CGRect(x: -500, y: -300, width: 2000, height: 1000),
            visibleFrames: [CGRect(x: 0, y: 0, width: 1000, height: 700)], titlebarHeight: 28)
        XCTAssertEqual(actual, CGRect(x: 0, y: 172, width: 1000, height: 500))
    }

    func testShownWindowContentStaysAtCapturePosition() throws {
        let screen = try XCTUnwrap(NSScreen.main)
        let sourceRect = CGRect(x: screen.visibleFrame.minX + 100, y: screen.visibleFrame.minY + 100,
                                width: 200, height: 150)
        let captured = CapturedImage(image: image(width: 400, height: 300,
            top: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1),
            bottom: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)),
            pointSize: sourceRect.size, sourceRect: sourceRect)
        let coordinator = CaptureCoordinator()
        coordinator.showImage(captured)
        let controller = try XCTUnwrap(coordinator.imageWindows.values.first)
        let window = try XCTUnwrap(controller.window)
        defer { window.close() }
        XCTAssertEqual(window.contentRect(forFrameRect: window.frame), sourceRect)
        XCTAssertFalse(controller.shouldCascadeWindows)
        XCTAssertEqual(controller.captured.image.width, 400)
    }

    private func opacityTestController(number: Int = 1) -> ImageWindowController {
        let original = image(width: 80, height: 60,
            top: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1),
            bottom: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        return ImageWindowController(captured: CapturedImage(image: original,
            pointSize: CGSize(width: 40, height: 30)), number: number)
    }

    private func scrollEvent(vertical: Int32, horizontal: Int32 = 0,
                             precise: Bool, momentum: Bool = false) throws -> NSEvent {
        // Construct unit-test events only; never post input to the OS.
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil,
            units: precise ? .pixel : .line, wheelCount: 2,
            wheel1: vertical, wheel2: horizontal, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: precise ? 1 : 0)
        if momentum {
            event.setIntegerValueField(.scrollWheelEventMomentumPhase,
                value: 2) // kCGMomentumScrollPhaseContinue in CGEventTypes.h
        }
        return try XCTUnwrap(NSEvent(cgEvent: event))
    }

    func testScrollChangesOnlyImageWindowUnderPointer() throws {
        let first = opacityTestController()
        let second = opacityTestController(number: 2)
        defer { first.close(); second.close() }
        let window = try XCTUnwrap(first.window)
        window.alphaValue = 0.6
        let view = try XCTUnwrap(window.contentView as? ImageView)
        let down = try scrollEvent(vertical: -1, precise: false)
        view.scrollWheel(with: down)
        XCTAssertLessThan(window.alphaValue, 0.6)
        XCTAssertEqual(second.window?.alphaValue, 1)
        view.scrollWheel(with: try scrollEvent(vertical: 1, precise: false))
        XCTAssertEqual(window.alphaValue, 0.6, accuracy: 0.0001)
    }

    func testTrackpadScrollIsSmoothAndLeavesExportedImageUnchanged() throws {
        let controller = opacityTestController()
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        let view = try XCTUnwrap(window.contentView as? ImageView)
        let before = try ImageSaveService.pngData(controller.captured.image)
        window.alphaValue = 0.6
        let event = try scrollEvent(vertical: -25, precise: true)
        XCTAssertTrue(event.hasPreciseScrollingDeltas)
        view.scrollWheel(with: event)
        XCTAssertEqual(window.alphaValue, 0.5, accuracy: 0.0001)
        XCTAssertEqual(try ImageSaveService.pngData(controller.captured.image), before)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        ClipboardService.copy(controller.captured.image, to: pasteboard)
        XCTAssertEqual(pasteboard.data(forType: .png), before)
    }

    func testOpacityBoundsAndImmediateDirectionReversal() throws {
        let controller = opacityTestController()
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        controller.adjustOpacity(by: -1000, precise: false)
        XCTAssertEqual(window.alphaValue, 0.2, accuracy: 0.0001)
        controller.adjustOpacity(by: 1, precise: false)
        XCTAssertEqual(window.alphaValue, 0.25, accuracy: 0.0001)
        controller.adjustOpacity(by: 1000, precise: true)
        XCTAssertEqual(window.alphaValue, 1, accuracy: 0.0001)
        controller.adjustOpacity(by: -1, precise: false)
        XCTAssertEqual(window.alphaValue, 0.95, accuracy: 0.0001)
    }

    func testHorizontalAndInertialScrollDoNotChangeOpacity() throws {
        let controller = opacityTestController()
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        let view = try XCTUnwrap(window.contentView as? ImageView)
        window.alphaValue = 0.6
        view.scrollWheel(with: try scrollEvent(vertical: 0, horizontal: 25, precise: true))
        XCTAssertEqual(window.alphaValue, 0.6, accuracy: 0.0001)
        let momentum = try scrollEvent(vertical: -25, precise: true, momentum: true)
        XCTAssertFalse(momentum.momentumPhase.isEmpty)
        view.scrollWheel(with: momentum)
        XCTAssertEqual(window.alphaValue, 0.6, accuracy: 0.0001)
    }
}
