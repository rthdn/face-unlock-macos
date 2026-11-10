import AppKit

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {

    let statusBarItem: NSStatusItem = NSStatusBar.system.statusItem(
        withLength: NSStatusItem.squareLength
    )

    let wakeMonitor: WakeMonitor = WakeMonitor()

    func applicationDidFinishLaunching(_ notification: Notification) {
        wakeMonitor.onLockedWake = {
            print("woke while locked")
        }
        wakeMonitor.onUnlock = {
            print("unlocked")
        }
        wakeMonitor.start()
        if let button: NSStatusBarButton = statusBarItem.button,
            let icon: NSImage = NSImage(
                systemSymbolName: "faceid", accessibilityDescription: "Face Unlock")
        {
            button.image = icon
        }
        let quitMenuItem: NSMenuItem = NSMenuItem(
            title: "Quit",
            action: #selector(quitApplication),
            keyEquivalent: "q"
        )
        quitMenuItem.target = self
        let menu: NSMenu = NSMenu()
        menu.addItem(quitMenuItem)
        statusBarItem.menu = menu
    }

    @objc
    func quitApplication() {
        NSApplication.shared.terminate(nil)
    }
}
