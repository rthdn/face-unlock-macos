import AppKit

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {

    let statusBarItem: NSStatusItem = NSStatusBar.system.statusItem(
        withLength: NSStatusItem.squareLength
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let button = statusBarItem.button,
            let icon = NSImage(systemSymbolName: "faceid", accessibilityDescription: "Face Unlock")
        {
            button.image = icon
        }
    }
}
