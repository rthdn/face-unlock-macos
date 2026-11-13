import AppKit
@preconcurrency import Vision

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {

    let statusBarItem: NSStatusItem = NSStatusBar.system.statusItem(
        withLength: NSStatusItem.squareLength
    )

    let wakeMonitor: WakeMonitor = WakeMonitor()

    var isScanning: Bool = false

    var scanTimeoutTask: Task<Void, Never>?

    let cameraCapture: CameraCapture = CameraCapture()

    func applicationDidFinishLaunching(_ notification: Notification) {
        wakeMonitor.onLockedWake = { [weak self] in
            guard let self: AppDelegate else { return }
            print("woke while locked")
            if !self.isScanning {
                self.isScanning = true
                print("start scan")
                self.cameraCapture.start()
                self.scanTimeoutTask = Task { [weak self] in
                    do {
                        try await Task.sleep(for: .seconds(10))
                    } catch { return }
                    guard let self: AppDelegate else { return }
                    self.isScanning = false
                    self.scanTimeoutTask = nil
                    self.cameraCapture.stop()
                    print("scan timed out")
                }
            }
        }
        wakeMonitor.onUnlock = { [weak self] in
            guard let self: AppDelegate else { return }
            print("unlocked")
            if self.isScanning {
                self.isScanning = false
                self.scanTimeoutTask?.cancel()
                self.scanTimeoutTask = nil
                self.cameraCapture.stop()
                print("stop scan")
            }
        }
        cameraCapture.faceAnalyzer.onBlink = { [weak self] in
            Task { @MainActor in
                guard let self: AppDelegate else { return }
                print("blink, scanning:", self.isScanning)
            }
        }
        cameraCapture.faceAnalyzer.onFaceEmbedding = { [weak self] faceEmbedding in
            Task { @MainActor in
                guard let self: AppDelegate else { return }
                print("embedding received, scanning:", self.isScanning)
            }
        }
        Task {
            do {
                let faceEmbeddingModel: VNCoreMLModel = try await FaceEmbeddingModel.load()
                print("model loaded:", faceEmbeddingModel)
                self.cameraCapture.setFaceEmbeddingModel(faceEmbeddingModel)
            } catch {
                print("model load failed:", error)
            }
        }
        cameraCapture.configure()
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
