import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    let coordinator = CaptureCoordinator()
    private var inactiveWindowOrder: WindowStackSnapshot?
    private var activationWindowOrder: WindowStackSnapshot?
    private var workspaceObserver: NSObjectProtocol?
    private var inputMonitor: Any?
    override init() {
        super.init()
        coordinator.onImageStackChanged = { [weak self] in
            self?.inactiveWindowOrder = .capture()
            self?.activationWindowOrder = nil
        }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let appItem = NSMenuItem(); menu.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        appMenu.addItem(withTitle: "MacRaptureを終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let fileItem = NSMenuItem(title: "ファイル", action: nil, keyEquivalent: ""); menu.addItem(fileItem)
        let file = NSMenu(title: "ファイル"); fileItem.submenu = file
        let new = file.addItem(withTitle: "新規キャプチャ", action: #selector(newCapture(_:)), keyEquivalent: "n"); new.target = self
        file.addItem(withTitle: "名前を付けて保存…", action: #selector(ImageWindowController.saveImage(_:)), keyEquivalent: "s")
        file.addItem(withTitle: "ウィンドウを閉じる", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let reveal = file.addItem(withTitle: "すべてのキャプチャを表示", action: #selector(revealAllCaptures(_:)), keyEquivalent: "")
        reveal.target = self
        let editItem = NSMenuItem(title: "編集", action: nil, keyEquivalent: ""); menu.addItem(editItem)
        let edit = NSMenu(title: "編集"); editItem.submenu = edit
        edit.addItem(withTitle: "画像をコピー", action: #selector(ImageWindowController.copyImage(_:)), keyEquivalent: "c")
        NSApp.mainMenu = menu
        // Keep a lightweight list of window numbers while another app is active.
        // No screenshots, periodic polling, accessibility permission, or other-app mutations.
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshInactiveWindowOrder() }
        }
        inputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            // Direct image clicks/shortcuts must not later reuse a Dock activation snapshot.
            MainActor.assumeIsolated {
                self?.activationWindowOrder = nil
                DispatchQueue.main.async { [weak self] in
                    guard NSApp.isActive, self?.coordinator.isCapturing == false else { return }
                    // Refresh after the click has actually reordered the image.
                    self?.inactiveWindowOrder = .capture()
                    self?.activationWindowOrder = nil
                }
            }
            return event
        }
        let environment = ProcessInfo.processInfo.environment
        if environment["XCTestConfigurationFilePath"] == nil && environment["XCTestBundlePath"] == nil && NSClassFromString("XCTestCase") == nil {
            coordinator.requestCapture()
        }
    }
    @objc func newCapture(_ sender: Any?) { coordinator.requestCapture() }
    @objc func revealAllCaptures(_ sender: Any?) {
        activationWindowOrder = nil
        coordinator.revealAllImages()
        // This command intentionally changes the stack. Do not later restore the
        // older, pre-reveal arrangement when the Dock is clicked again.
        inactiveWindowOrder = .capture()
        activationWindowOrder = nil
    }
    func applicationWillBecomeActive(_ notification: Notification) {
        activationWindowOrder = inactiveWindowOrder ?? .capture()
    }
    func applicationDidResignActive(_ notification: Notification) {
        inactiveWindowOrder = .capture()
        refreshInactiveWindowOrder()
    }
    private func refreshInactiveWindowOrder() {
        // Allow the newly active app's WindowServer ordering to finish. This is
        // a one-shot metadata refresh, not a delay in the capture path.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard !NSApp.isActive else { return }
            self?.inactiveWindowOrder = .capture()
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        coordinator.requestCapture(restoring: takeDockCaptureOrder())
        return false
    }
    func takeDockCaptureOrder() -> WindowStackSnapshot {
        let order = activationWindowOrder ?? .capture()
        activationWindowOrder = nil
        return order
    }
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        if !sender.isActive { inactiveWindowOrder = .capture() }
        let menu = NSMenu()
        let reveal = menu.addItem(withTitle: "すべてのキャプチャを表示",
            action: #selector(revealAllCaptures(_:)), keyEquivalent: "")
        reveal.target = self
        return menu
    }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(revealAllCaptures(_:)) {
            return !coordinator.isCapturing && !coordinator.imageWindows.isEmpty
        }
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
        if let inputMonitor { NSEvent.removeMonitor(inputMonitor) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
