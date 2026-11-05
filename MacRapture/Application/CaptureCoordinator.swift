import AppKit

@MainActor
final class CaptureCoordinator {
    private var busy = false
    private var overlays: [SelectionWindow] = []
    private var observers: [NSObjectProtocol] = []
    private(set) var imageWindows: [UUID: ImageWindowController] = [:]
    private var nextNumber = 1
    func showImage(_ image: CapturedImage) {
        let id = UUID()
        let controller = ImageWindowController(captured: image, number: nextNumber)
        controller.onNewCapture = { [weak self] in self?.requestCapture() }
        nextNumber += 1
        controller.onClose = { [weak self] in self?.imageWindows.removeValue(forKey: id) }
        imageWindows[id] = controller
        controller.showWindow(nil); controller.window?.makeKeyAndOrderFront(nil)
    }
    private func finish(_ rect: CGRect?, snapshots: [DisplaySnapshot]) {
        observers.forEach { NotificationCenter.default.removeObserver($0) }; observers.removeAll()
        let windows = overlays; overlays.removeAll()
        windows.forEach { $0.orderOut(nil); $0.close() }
        busy = false
        guard let rect else { return }
        do { showImage(try ScreenCaptureService.compose(rect, from: snapshots)) }
        catch { showError(error) }
    }
    private func showError(_ error: Error) {
        let alert = NSAlert(); alert.messageText = "キャプチャできませんでした"
        alert.informativeText = error.localizedDescription; alert.runModal()
    }
    func requestCapture() {
        guard !busy else { return }
        busy = true
        NSApp.activate(ignoringOtherApps: true)
        guard CGPreflightScreenCaptureAccess() else {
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
        Task { @MainActor [self] in
            do {
                let snapshots = try await ScreenCaptureService().capture()
                guard NSApp.isActive else { busy = false; return }
                let session = SelectionSession()
                let views = snapshots.map { snapshot -> SelectionView in
                    let window = SelectionWindow(frame: snapshot.frame)
                    let view = SelectionView(snapshots: snapshots, desktop: snapshot.frame, session: session)
                    view.onFinish = { [weak self] rect in self?.finish(rect, snapshots: snapshots) }
                    window.contentView = view; overlays.append(window)
                    return view
                }
                session.onChange = { [weak self] in self?.overlays.forEach { $0.contentView?.needsDisplay = true } }
                for name in [NSApplication.didResignActiveNotification, NSApplication.didChangeScreenParametersNotification] {
                    observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { self?.finish(nil, snapshots: []) }
                    })
                }
                for (window, view) in zip(overlays, views) {
                    window.orderFrontRegardless(); window.makeFirstResponder(view)
                }
                let activeWindow = overlays.first { $0.frame.contains(NSEvent.mouseLocation) } ?? overlays.first
                activeWindow?.makeKeyAndOrderFront(nil)
            } catch { busy = false; showError(error) }
        }
    }
}
