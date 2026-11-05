import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = CaptureCoordinator()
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
        let editItem = NSMenuItem(title: "編集", action: nil, keyEquivalent: ""); menu.addItem(editItem)
        let edit = NSMenu(title: "編集"); editItem.submenu = edit
        edit.addItem(withTitle: "画像をコピー", action: #selector(ImageWindowController.copyImage(_:)), keyEquivalent: "c")
        NSApp.mainMenu = menu
        let environment = ProcessInfo.processInfo.environment
        if environment["XCTestConfigurationFilePath"] == nil && environment["XCTestBundlePath"] == nil && NSClassFromString("XCTestCase") == nil {
            coordinator.requestCapture()
        }
    }
    @objc func newCapture(_ sender: Any?) { coordinator.requestCapture() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        coordinator.requestCapture(); return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
