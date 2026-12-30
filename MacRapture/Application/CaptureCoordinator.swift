import AppKit

struct WindowStackSnapshot {
    struct Placement: Equatable {
        let window: Int
        let mode: NSWindow.OrderingMode
        let anchor: Int
    }
    let frontToBack: [Int]

    @MainActor static func capture() -> WindowStackSnapshot {
        // Image windows live at the normal level. Dock/menu/overlay windows must
        // never be anchors for restoring them: ordering across levels is not a
        // meaningful way to preserve the visible document-window stack.
        let numbers = NSWindow.windowNumbers(options: .allApplications)?.map(\.intValue) ?? []
        let metadata = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let normalNumbers = Set(metadata.compactMap { info -> Int? in
            guard (info[kCGWindowLayer as String] as? NSNumber)?.intValue == NSWindow.Level.normal.rawValue else { return nil }
            return (info[kCGWindowNumber as String] as? NSNumber)?.intValue
        })
        // Newly created AppKit windows may not have their final level reflected
        // in Quartz yet. Use the authoritative local value for our own windows.
        let ownLevels = Dictionary(uniqueKeysWithValues: NSApp.windows.filter { $0.windowNumber > 0 }
            .map { ($0.windowNumber, $0.level) })
        return WindowStackSnapshot(frontToBack: numbers.filter {
            if let level = ownLevels[$0] { return level == .normal }
            return normalNumbers.contains($0)
        })
    }

    func placements(for imageWindows: Set<Int>, stillVisible: Set<Int>) -> [Placement] {
        frontToBack.enumerated().compactMap { index, number in
            guard imageWindows.contains(number), stillVisible.contains(number) else { return nil }
            if let above = frontToBack[..<index].reversed().first(where: stillVisible.contains) {
                return Placement(window: number, mode: .below, anchor: above)
            }
            if let below = frontToBack.dropFirst(index + 1).first(where: stillVisible.contains) {
                return Placement(window: number, mode: .above, anchor: below)
            }
            return nil
        }
    }

    @MainActor func restore(_ images: [NSWindow]) {
        let windows = images.filter { $0.isVisible && !$0.isMiniaturized && $0.isOnActiveSpace }
        let byNumber = Dictionary(uniqueKeysWithValues: windows.map { ($0.windowNumber, $0) })
        let visible = Set(NSWindow.windowNumbers(options: .allApplications)?.map(\.intValue) ?? [])
        for placement in placements(for: Set(byNumber.keys), stillVisible: visible) {
            // Reorder only our own images; never move or activate another app.
            byNumber[placement.window]?.order(placement.mode, relativeTo: placement.anchor)
        }
    }
}

@MainActor
final class CaptureCoordinator {
    private var busy = false
    private var overlays: [SelectionWindow] = []
    private var observers: [NSObjectProtocol] = []
    private var selectionWindowOrder: WindowStackSnapshot?
    private var stackRevision = 0
    private(set) var imageWindows: [UUID: ImageWindowController] = [:]
    private var nextNumber = 1
    var isCapturing: Bool { busy }
    var onImageStackChanged: (@MainActor () -> Void)?

    func revealAllImages() {
        guard !busy else { return }
        stackRevision += 1
        let windows = imageWindows.values.compactMap(\.window).sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        for window in windows {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.orderFrontRegardless()
        }
        windows.last?.makeKeyAndOrderFront(nil)
        windows.last?.makeMain()
        if !windows.isEmpty {
            NSApp.activate()
            windows.last?.orderFrontRegardless()
        }
        onImageStackChanged?()
    }
    @discardableResult
    func showImage(_ image: CapturedImage) -> ImageWindowController {
        stackRevision += 1
        let id = UUID()
        let controller = ImageWindowController(captured: image, number: nextNumber)
        controller.onNewCapture = { [weak self] in self?.requestCapture() }
        nextNumber += 1
        controller.onClose = { [weak self] in self?.imageWindows.removeValue(forKey: id) }
        imageWindows[id] = controller
        controller.showWindow(nil); controller.window?.makeKeyAndOrderFront(nil)
        controller.window?.makeMain()
        controller.window?.orderFrontRegardless()
        onImageStackChanged?()
        return controller
    }
    func completeSelection(_ rect: CGRect?, snapshots: [DisplaySnapshot]) {
        guard busy else { return }
        observers.forEach { NotificationCenter.default.removeObserver($0) }; observers.removeAll()
        let order = selectionWindowOrder
        selectionWindowOrder = nil
        var capturedWindow: NSWindow?
        var captureError: Error?
        if let rect {
            do {
                // Assign the NEW image as key/main before the overlay closes.
                // Otherwise AppKit can raise the previous main image window.
                capturedWindow = showImage(try ScreenCaptureService.compose(rect, from: snapshots)).window
            } catch { captureError = error }
        }
        let windows = overlays; overlays.removeAll()
        windows.forEach { $0.orderOut(nil); $0.close() }
        restoreAfterSelection(order, showing: capturedWindow)
        busy = false
        stackRevision += 1
        let revision = stackRevision
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // AppKit can finish key-window reassignment on the next event-loop turn.
        // Restore again after that, unless another capture/reveal/focus change won.
        DispatchQueue.main.async { [weak self, weak capturedWindow] in
            guard let self, self.stackRevision == revision, !self.busy,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == frontmost else { return }
            self.restoreAfterSelection(order, showing: capturedWindow)
        }
        if let captureError { showError(captureError) }
    }
    private func restoreAfterSelection(_ order: WindowStackSnapshot?, showing capturedWindow: NSWindow?) {
        order?.restore(imageWindows.values.compactMap(\.window))
        // The new window was not in the saved stack. Keep only that window in front.
        if let capturedWindow, capturedWindow.isVisible {
            capturedWindow.makeKeyAndOrderFront(nil)
            capturedWindow.makeMain()
            capturedWindow.orderFrontRegardless()
        }
        onImageStackChanged?()
    }
    private func showError(_ error: Error) {
        let alert = NSAlert(); alert.messageText = "キャプチャできませんでした"
        alert.informativeText = error.localizedDescription; alert.runModal()
    }
    func requestCapture(restoring order: WindowStackSnapshot? = nil) {
        guard !busy else { return }
        stackRevision += 1
        busy = true
        guard CGPreflightScreenCaptureAccess() else {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = "画面収録の許可が必要です"
            alert.informativeText = "システム設定の「プライバシーとセキュリティ」→「画面収録」でMacRaptureを許可してください。許可後はCommand+Nで再試行し、必要ならアプリを再起動してください。"
            alert.addButton(withTitle: "システム設定を開く")
            alert.addButton(withTitle: "キャンセル")
            if alert.runModal() == .alertFirstButtonReturn {
                CGRequestScreenCaptureAccess()
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
            busy = false
            return
        }
        // Preserve the desktop's current stacking order until screenshots finish.
        let requestingApplication = NSWorkspace.shared.frontmostApplication?.processIdentifier
        Task { @MainActor [self] in
            do {
                if let order {
                    // Dock activation may have raised existing image windows before
                    // the reopen event. Restore their previous z-order before capture.
                    order.restore(imageWindows.values.compactMap(\.window))
                    await Task.yield()
                }
                let selectionOrder = order ?? .capture()
                let snapshots = try await ScreenCaptureService().capture()
                guard NSApp.isActive || NSWorkspace.shared.frontmostApplication?.processIdentifier == requestingApplication else {
                    busy = false
                    return
                }
                presentSelection(snapshots: snapshots, preserving: selectionOrder)
            } catch { busy = false; showError(error) }
        }
    }

    func presentSelection(snapshots: [DisplaySnapshot], preserving order: WindowStackSnapshot) {
        stackRevision += 1
        busy = true
        selectionWindowOrder = order
        let session = SelectionSession()
        let views = snapshots.map { snapshot -> SelectionView in
            let window = SelectionWindow(frame: snapshot.frame)
            let view = SelectionView(snapshots: snapshots, desktop: snapshot.frame, session: session)
            view.onFinish = { [weak self] rect in self?.completeSelection(rect, snapshots: snapshots) }
            window.contentView = view; overlays.append(window)
            return view
        }
        session.onChange = { [weak self] in self?.overlays.forEach { $0.contentView?.needsDisplay = true } }
        for name in [NSApplication.didResignActiveNotification, NSApplication.didChangeScreenParametersNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.completeSelection(nil, snapshots: []) }
            })
        }
        for (window, view) in zip(overlays, views) {
            window.orderFrontRegardless(); window.makeFirstResponder(view)
        }
        let activeWindow = overlays.first { $0.frame.contains(NSEvent.mouseLocation) } ?? overlays.first
        activeWindow?.makeKeyAndOrderFront(nil)
        activeWindow?.makeMain()
        NSApp.activate()
    }
}
