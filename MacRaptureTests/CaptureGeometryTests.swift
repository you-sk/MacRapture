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

    func testSelectionTakesMainAndKeyRolesFromExistingImage() async throws {
        let existing = opacityTestController()
        let imageWindow = try XCTUnwrap(existing.window)
        existing.showWindow(nil)
        imageWindow.makeKeyAndOrderFront(nil)
        imageWindow.makeMain()
        let selection = SelectionWindow(frame: CGRect(x: 100, y: 100, width: 300, height: 200))
        defer { selection.close(); existing.close() }
        selection.makeKeyAndOrderFront(nil)
        selection.makeMain()
        NSApp.activate()
        // Activation and key-window notifications are delivered asynchronously.
        for _ in 0..<100 {
            if selection.isKeyWindow && selection.isMainWindow { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        guard NSApp.isActive else {
            throw XCTSkip("The test host was not allowed to activate in this GUI session")
        }
        XCTAssertTrue(selection.isKeyWindow)
        XCTAssertTrue(selection.isMainWindow)
        XCTAssertFalse(imageWindow.isKeyWindow)
        XCTAssertFalse(imageWindow.isMainWindow)
        XCTAssertTrue(imageWindow.isVisible)
    }

    func testStackRestorationPreservesInterleavedImagesAndOtherWindows() {
        let snapshot = WindowStackSnapshot(frontToBack: [10, 20, 30, 40])
        XCTAssertEqual(snapshot.placements(for: [20, 40], stillVisible: [10, 20, 30, 40]), [
            .init(window: 20, mode: .below, anchor: 10),
            .init(window: 40, mode: .below, anchor: 30)
        ])
    }

    func testStackRestorationSkipsClosedAnchorsAndMinimizedImages() {
        let snapshot = WindowStackSnapshot(frontToBack: [10, 20, 30, 40])
        XCTAssertEqual(snapshot.placements(for: [20, 40], stillVisible: [20, 30]), [
            .init(window: 20, mode: .above, anchor: 30)
        ])
        XCTAssertTrue(snapshot.placements(for: [99], stillVisible: [99]).isEmpty)
    }

    func testStackRestorationHandlesMultipleAdjacentImages() {
        let snapshot = WindowStackSnapshot(frontToBack: [10, 20, 30, 40])
        XCTAssertEqual(snapshot.placements(for: [20, 30], stillVisible: [10, 20, 30, 40]), [
            .init(window: 20, mode: .below, anchor: 10),
            .init(window: 30, mode: .below, anchor: 20)
        ])
    }

    func testRaisedImageReturnsBetweenCoveringAndBackgroundWindows() throws {
        let imageController = opacityTestController()
        let imageWindow = try XCTUnwrap(imageController.window)
        let background = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 200, height: 150),
            styleMask: .titled, backing: .buffered, defer: false)
        let covering = NSWindow(contentRect: background.frame, styleMask: .titled, backing: .buffered, defer: false)
        background.isReleasedWhenClosed = false
        covering.isReleasedWhenClosed = false
        defer { covering.close(); imageController.close(); background.close() }
        background.orderFrontRegardless()
        imageWindow.orderFrontRegardless()
        covering.orderFrontRegardless()
        let snapshot = WindowStackSnapshot.capture()
        imageWindow.orderFrontRegardless() // Model the unwanted Dock promotion.
        snapshot.restore([imageWindow])
        let order = try XCTUnwrap(NSWindow.windowNumbers(options: .allApplications)?.map(\.intValue))
        let imageIndex = try XCTUnwrap(order.firstIndex(of: imageWindow.windowNumber))
        let coveringIndex = try XCTUnwrap(order.firstIndex(of: covering.windowNumber))
        let backgroundIndex = try XCTUnwrap(order.firstIndex(of: background.windowNumber))
        XCTAssertLessThan(coveringIndex, imageIndex)
        XCTAssertLessThan(imageIndex, backgroundIndex)
        XCTAssertTrue(imageWindow.isVisible)
    }

    func testRevealAllRestoresHiddenCaptures() throws {
        let coordinator = CaptureCoordinator()
        let source = opacityTestController().captured
        coordinator.showImage(source)
        coordinator.showImage(source)
        let controllers = Array(coordinator.imageWindows.values)
        defer { controllers.forEach { $0.close() } }
        let first = try XCTUnwrap(controllers[0].window)
        let hidden = try XCTUnwrap(controllers[1].window)
        first.orderOut(nil)
        hidden.orderOut(nil)
        XCTAssertFalse(first.isVisible)
        XCTAssertFalse(hidden.isVisible)
        coordinator.revealAllImages()
        XCTAssertTrue(first.isVisible)
        XCTAssertTrue(hidden.isVisible)
        XCTAssertEqual(coordinator.imageWindows.count, 2)
        XCTAssertFalse(coordinator.isCapturing)
    }

    func testRevealAllRestoresMinimizedCapture() async throws {
        let coordinator = CaptureCoordinator()
        coordinator.showImage(opacityTestController().captured)
        let controller = try XCTUnwrap(coordinator.imageWindows.values.first)
        let window = try XCTUnwrap(controller.window)
        defer { controller.close() }
        window.miniaturize(nil)
        for _ in 0..<50 {
            if window.isMiniaturized { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        guard window.isMiniaturized else {
            throw XCTSkip("The GUI session did not allow the test window to minimize")
        }
        coordinator.revealAllImages()
        for _ in 0..<50 {
            if !window.isMiniaturized && window.isVisible { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertFalse(window.isMiniaturized)
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(coordinator.imageWindows.count, 1)
    }

    func testImageCanBeRestoredBehindAnotherApplicationsWindow() throws {
        let metadata = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let process = ProcessInfo.processInfo.processIdentifier
        let externalNumber = metadata.first {
            ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 &&
            ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value != process
        }?[kCGWindowNumber as String] as? NSNumber
        guard let externalNumber else { throw XCTSkip("No other application's window is available") }
        let controller = opacityTestController()
        let window = try XCTUnwrap(controller.window)
        defer { controller.close() }
        window.orderFrontRegardless()
        let snapshot = WindowStackSnapshot(frontToBack: [externalNumber.intValue, window.windowNumber])
        snapshot.restore([window])
        let order = try XCTUnwrap(NSWindow.windowNumbers(options: .allApplications)?.map(\.intValue))
        let externalIndex = try XCTUnwrap(order.firstIndex(of: externalNumber.intValue))
        let imageIndex = try XCTUnwrap(order.firstIndex(of: window.windowNumber))
        XCTAssertLessThan(externalIndex, imageIndex)
    }

    func testDockMenuRevealsCapturesWithoutStartingCapture() throws {
        let delegate = AppDelegate()
        let menu = try XCTUnwrap(delegate.applicationDockMenu(NSApp))
        let item = try XCTUnwrap(menu.items.first)
        XCTAssertEqual(item.title, "すべてのキャプチャを表示")
        XCTAssertTrue(item.target === delegate)
        XCTAssertEqual(item.action, #selector(AppDelegate.revealAllCaptures(_:)))
        XCTAssertFalse(delegate.validateMenuItem(item))
        let source = opacityTestController().captured
        delegate.coordinator.showImage(source)
        let controller = try XCTUnwrap(delegate.coordinator.imageWindows.values.first)
        defer { controller.close() }
        XCTAssertTrue(delegate.validateMenuItem(item))
        delegate.revealAllCaptures(nil)
        XCTAssertFalse(delegate.coordinator.isCapturing)
        XCTAssertEqual(delegate.coordinator.imageWindows.count, 1)
    }

    private func selectionCompletionFixture() throws -> (coordinator: CaptureCoordinator,
        original: ImageWindowController, covering: NSWindow, snapshot: DisplaySnapshot) {
        let coordinator = CaptureCoordinator()
        let original = coordinator.showImage(opacityTestController().captured)
        let imageWindow = try XCTUnwrap(original.window)
        let covering = NSWindow(contentRect: imageWindow.frame, styleMask: .titled,
                                backing: .buffered, defer: false)
        covering.isReleasedWhenClosed = false
        imageWindow.orderFrontRegardless()
        covering.orderFrontRegardless()
        let order = WindowStackSnapshot.capture()
        let snapshot = DisplaySnapshot(frame: CGRect(x: 100, y: 100, width: 300, height: 200),
            image: image(width: 600, height: 400,
                top: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1),
                bottom: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)))
        coordinator.presentSelection(snapshots: [snapshot], preserving: order)
        return (coordinator, original, covering, snapshot)
    }

    private func nextMainQueueTurn() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    func testCompletingSelectionLeavesOldImageBehindAndOnlyNewImageInFront() async throws {
        let fixture = try selectionCompletionFixture()
        let coordinator = fixture.coordinator
        let oldWindow = try XCTUnwrap(fixture.original.window)
        defer {
            coordinator.completeSelection(nil, snapshots: [])
            Array(coordinator.imageWindows.values).forEach { $0.close() }
            fixture.covering.close()
        }
        // Model both immediate and deferred promotion when the overlay closes.
        oldWindow.orderFrontRegardless()
        DispatchQueue.main.async { oldWindow.orderFrontRegardless() }
        coordinator.completeSelection(CGRect(x: 120, y: 120, width: 100, height: 60),
                                      snapshots: [fixture.snapshot])
        await nextMainQueueTurn()
        XCTAssertEqual(coordinator.imageWindows.count, 2)
        let newImage = try XCTUnwrap(coordinator.imageWindows.values.first { $0 !== fixture.original })
        let newWindow = try XCTUnwrap(newImage.window)
        let order = try XCTUnwrap(NSWindow.windowNumbers(options: .allApplications)?.map(\.intValue))
        let oldIndex = try XCTUnwrap(order.firstIndex(of: oldWindow.windowNumber))
        let coverIndex = try XCTUnwrap(order.firstIndex(of: fixture.covering.windowNumber))
        let newIndex = try XCTUnwrap(order.firstIndex(of: newWindow.windowNumber))
        XCTAssertLessThan(newIndex, coverIndex)
        XCTAssertLessThan(coverIndex, oldIndex)
        XCTAssertFalse(coordinator.isCapturing)
        XCTAssertEqual(newImage.captured.image.width, 200)
    }

    func testCancellingSelectionRestoresExistingImageStackAfterOverlayCloses() async throws {
        let fixture = try selectionCompletionFixture()
        let coordinator = fixture.coordinator
        let oldWindow = try XCTUnwrap(fixture.original.window)
        defer { fixture.original.close(); fixture.covering.close() }
        oldWindow.orderFrontRegardless()
        DispatchQueue.main.async { oldWindow.orderFrontRegardless() }
        coordinator.completeSelection(nil, snapshots: [])
        await nextMainQueueTurn()
        let order = try XCTUnwrap(NSWindow.windowNumbers(options: .allApplications)?.map(\.intValue))
        XCTAssertLessThan(try XCTUnwrap(order.firstIndex(of: fixture.covering.windowNumber)),
                          try XCTUnwrap(order.firstIndex(of: oldWindow.windowNumber)))
        XCTAssertEqual(coordinator.imageWindows.count, 1)
        XCTAssertFalse(coordinator.isCapturing)
    }

    func testRevealAllAfterSelectionIsNotUndoneByDeferredStackRestore() async throws {
        let fixture = try selectionCompletionFixture()
        let coordinator = fixture.coordinator
        let oldWindow = try XCTUnwrap(fixture.original.window)
        defer { fixture.original.close(); fixture.covering.close() }
        coordinator.completeSelection(nil, snapshots: [])
        coordinator.revealAllImages()
        await nextMainQueueTurn()
        let order = try XCTUnwrap(NSWindow.windowNumbers(options: .allApplications)?.map(\.intValue))
        XCTAssertLessThan(try XCTUnwrap(order.firstIndex(of: oldWindow.windowNumber)),
                          try XCTUnwrap(order.firstIndex(of: fixture.covering.windowNumber)))
    }

    func testVisibleFrontImageAndCoveredImageKeepDifferentPositions() throws {
        let coordinator = CaptureCoordinator()
        let old = coordinator.showImage(opacityTestController().captured)
        let oldWindow = try XCTUnwrap(old.window)
        let covering = NSWindow(contentRect: oldWindow.frame, styleMask: .titled,
                                backing: .buffered, defer: false)
        covering.isReleasedWhenClosed = false
        covering.orderFrontRegardless()
        let front = coordinator.showImage(opacityTestController().captured)
        let frontWindow = try XCTUnwrap(front.window)
        defer { old.close(); front.close(); covering.close() }
        let baseline = WindowStackSnapshot.capture()
        oldWindow.orderFrontRegardless() // Dock raises an image that had been covered.
        baseline.restore([oldWindow, frontWindow])
        let order = try XCTUnwrap(NSWindow.windowNumbers(options: .allApplications)?.map(\.intValue))
        let coverIndex = try XCTUnwrap(order.firstIndex(of: covering.windowNumber))
        XCTAssertLessThan(try XCTUnwrap(order.firstIndex(of: frontWindow.windowNumber)), coverIndex)
        XCTAssertLessThan(coverIndex, try XCTUnwrap(order.firstIndex(of: oldWindow.windowNumber)))
    }

    func testNewCaptureInvalidatesStaleDockActivationOrder() throws {
        let delegate = AppDelegate()
        let old = delegate.coordinator.showImage(opacityTestController().captured)
        let oldWindow = try XCTUnwrap(old.window)
        let covering = NSWindow(contentRect: oldWindow.frame, styleMask: .titled,
                                backing: .buffered, defer: false)
        covering.isReleasedWhenClosed = false
        covering.orderFrontRegardless()
        delegate.applicationDidResignActive(Notification(name: NSApplication.didResignActiveNotification, object: NSApp))
        delegate.applicationWillBecomeActive(Notification(name: NSApplication.willBecomeActiveNotification, object: NSApp))
        let newest = delegate.coordinator.showImage(opacityTestController().captured)
        let newWindow = try XCTUnwrap(newest.window)
        defer { old.close(); newest.close(); covering.close() }
        let baseline = delegate.takeDockCaptureOrder()
        XCTAssertTrue(baseline.frontToBack.contains(newWindow.windowNumber))
        baseline.restore([oldWindow, newWindow])
        let order = try XCTUnwrap(NSWindow.windowNumbers(options: .allApplications)?.map(\.intValue))
        let coverIndex = try XCTUnwrap(order.firstIndex(of: covering.windowNumber))
        XCTAssertLessThan(try XCTUnwrap(order.firstIndex(of: newWindow.windowNumber)), coverIndex)
        XCTAssertLessThan(coverIndex, try XCTUnwrap(order.firstIndex(of: oldWindow.windowNumber)))
    }

    func testStackSnapshotExcludesHighLevelSelectionAndSystemWindows() throws {
        let image = opacityTestController()
        let imageWindow = try XCTUnwrap(image.window)
        let overlay = SelectionWindow(frame: CGRect(x: 100, y: 100, width: 200, height: 150))
        defer { overlay.close(); image.close() }
        imageWindow.orderFrontRegardless()
        overlay.orderFrontRegardless()
        let baseline = WindowStackSnapshot.capture()
        XCTAssertTrue(baseline.frontToBack.contains(imageWindow.windowNumber))
        XCTAssertFalse(baseline.frontToBack.contains(overlay.windowNumber))
    }
}
