import AppKit
import ServiceManagement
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

    var isEnrolling: Bool = false

    var enrollmentEmbeddings: [[Float]] = []

    var enrolledFaceProfile: FaceProfile?

    // เกณฑ์ตั้งต้น: หน้าเจ้าของผ่านกล้อง Mac ได้ ~0.75–0.98, คนอื่นจากรูปมือถือได้ ≤ ~0.31
    // ตั้งเอียงไปทางสูง เพราะยอมรับคนผิด = ปลดล็อกเครื่องให้คนอื่น ส่วนปฏิเสธเจ้าของ = แค่พิมพ์รหัสเอง
    let matchScoreThreshold: Float = 0.7

    let requiredConsecutiveMatches: Int = 2

    var consecutiveMatchCount: Int = 0

    // นับกะพริบเฉพาะตอนที่คะแนนล่าสุดผ่านเกณฑ์ (หน้าที่กะพริบต้องเป็นหน้าที่ตรง)
    // การกะพริบคือด่านเดียวที่กันรูปถ่าย
    var isLatestEmbeddingMatched: Bool = false

    var hasMatchedDuringScan: Bool = false

    var hasBlinkedWhileMatched: Bool = false

    var startAtLoginMenuItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        wakeMonitor.onLockedWake = { [weak self] in
            guard let self: AppDelegate else { return }
            if !self.isScanning {
                self.isScanning = true
                self.resetScanDecision()
                print("start scan")
                do {
                    let loadedFaceProfile: FaceProfile? = try FaceProfileStore.load()
                    if loadedFaceProfile == nil {
                        print("no face enrolled")
                    }
                    // embedding จากโมเดลคนละตัวเทียบกันไม่ได้ ต้อง enroll ใหม่
                    if let loadedFaceProfile: FaceProfile = loadedFaceProfile,
                        loadedFaceProfile.modelName != FaceEmbeddingModel.modelName
                    {
                        print("face profile is from another model, enroll again")
                        self.enrolledFaceProfile = nil
                    } else {
                        self.enrolledFaceProfile = loadedFaceProfile
                    }
                } catch {
                    print("profile load failed:", error)
                    self.enrolledFaceProfile = nil
                }
                self.cameraCapture.start()
                self.scanTimeoutTask = Task { [weak self] in
                    do {
                        try await Task.sleep(for: .seconds(10))
                    } catch { return }
                    guard let self: AppDelegate else { return }
                    self.finishScan()
                    print("scan timed out")
                }
            }
        }
        wakeMonitor.onUnlock = { [weak self] in
            guard let self: AppDelegate else { return }
            if self.isScanning {
                self.finishScan()
                print("stop scan")
            }
        }
        cameraCapture.faceAnalyzer.onBlink = { [weak self] in
            Task { @MainActor in
                guard let self: AppDelegate else { return }
                if self.isScanning && self.isLatestEmbeddingMatched {
                    self.hasBlinkedWhileMatched = true
                    self.evaluateScanResult()
                }
            }
        }
        cameraCapture.faceAnalyzer.onFaceEmbedding = { [weak self] faceEmbedding in
            Task { @MainActor in
                guard let self: AppDelegate else { return }
                if self.isScanning {
                    guard let enrolledFaceProfile: FaceProfile = self.enrolledFaceProfile else {
                        return
                    }
                    let matchScore: Float = enrolledFaceProfile.highestSimilarity(to: faceEmbedding)
                    if matchScore >= self.matchScoreThreshold {
                        self.consecutiveMatchCount += 1
                        self.isLatestEmbeddingMatched = true
                        if self.consecutiveMatchCount >= self.requiredConsecutiveMatches {
                            self.hasMatchedDuringScan = true
                        }
                    } else {
                        self.consecutiveMatchCount = 0
                        self.isLatestEmbeddingMatched = false
                    }
                    self.evaluateScanResult()
                    return
                }
                if !self.isEnrolling {
                    return
                }
                self.enrollmentEmbeddings.append(faceEmbedding)
                print("enrolled \(self.enrollmentEmbeddings.count)/20")
                if self.enrollmentEmbeddings.count == 20 {
                    self.cameraCapture.stop()
                    self.isEnrolling = false
                    let faceProfile: FaceProfile = FaceProfile(
                        modelName: FaceEmbeddingModel.modelName,
                        createdAt: Date(),
                        embeddings: self.enrollmentEmbeddings
                    )
                    do {
                        try FaceProfileStore.save(faceProfile)
                        print("enrollment saved")
                    } catch {
                        print("enrollment save failed:", error)
                    }
                    self.enrollmentEmbeddings.removeAll()
                }
            }
        }
        Task {
            do {
                let faceEmbeddingModel: VNCoreMLModel = try await FaceEmbeddingModel.load()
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
        let menu: NSMenu = NSMenu()

        let enrollMenuItem: NSMenuItem = NSMenuItem(
            title: "Enroll Face",
            action: #selector(startEnrollment),
            keyEquivalent: ""
        )
        enrollMenuItem.target = self
        menu.addItem(enrollMenuItem)

        let passwordMenuItem: NSMenuItem = NSMenuItem(
            title: "Set Password",
            action: #selector(showSetPasswordDialog),
            keyEquivalent: ""
        )
        passwordMenuItem.target = self
        menu.addItem(passwordMenuItem)

        let startAtLoginItem: NSMenuItem = NSMenuItem(
            title: "Start at Login",
            action: #selector(toggleStartAtLogin),
            keyEquivalent: ""
        )
        startAtLoginItem.target = self
        menu.addItem(startAtLoginItem)
        startAtLoginMenuItem = startAtLoginItem

        let quitMenuItem: NSMenuItem = NSMenuItem(
            title: "Quit",
            action: #selector(quitApplication),
            keyEquivalent: "q"
        )
        quitMenuItem.target = self
        menu.addItem(quitMenuItem)

        statusBarItem.menu = menu
        updateStartAtLoginMenuState()
    }

    @objc
    func quitApplication() {
        NSApplication.shared.terminate(nil)
    }

    @objc
    func startEnrollment() {
        if isScanning || isEnrolling {
            print("enrollment skipped: already scanning or enrolling")
            return
        }
        isEnrolling = true
        enrollmentEmbeddings.removeAll()
        cameraCapture.start()
        print("enrolling: look at the camera and slowly turn your head")
    }

    @objc
    func showSetPasswordDialog() {
        NSApp.activate()
        let passwordField: NSSecureTextField = NSSecureTextField(
            frame: NSRect(
                x: 0,
                y: 0,
                width: 240,
                height: 24
            )
        )
        let passwordAlert: NSAlert = NSAlert()
        passwordAlert.messageText = "Set your Mac login password"
        passwordAlert.informativeText =
            "It is stored in your Keychain and typed on the lock screen after your face is recognized. "
            + "Enter your exact login password: a wrong one is typed as a failed login attempt."
        passwordAlert.accessoryView = passwordField
        passwordAlert.addButton(withTitle: "Save")
        passwordAlert.addButton(withTitle: "Cancel")
        passwordAlert.window.initialFirstResponder = passwordField
        let response: NSApplication.ModalResponse = passwordAlert.runModal()

        // ปุ่มแรก คือ Save; อย่างอื่นคือยกเลิก ห้ามแตะรหัสเดิมใน Keychain
        guard response == .alertFirstButtonReturn else {
            return
        }
        guard !passwordField.stringValue.isEmpty else {
            print("empty password, not saved")
            return
        }
        // ห้าม print รหัส: error ของ Keychain มีแค่รหัส
        do {
            try PasswordStore.save(password: passwordField.stringValue)
            print("password saved")
        } catch {
            print("password save failed:", error)
        }
    }

    func resetScanDecision() {
        consecutiveMatchCount = 0
        isLatestEmbeddingMatched = false
        hasMatchedDuringScan = false
        hasBlinkedWhileMatched = false
    }

    /// จบการสแกนทุกกรณี (ปลดล็อก / หมดเวลา / ผ่าน): ปิดกล้อง ล้างโปรไฟล์และสถานะออกจากหน่วยความจำ
    func finishScan() {
        isScanning = false
        scanTimeoutTask?.cancel()
        scanTimeoutTask = nil
        cameraCapture.stop()
        enrolledFaceProfile = nil
        resetScanDecision()
    }

    func evaluateScanResult() {
        if hasMatchedDuringScan && hasBlinkedWhileMatched {
            print("PASS")
            finishScan()
            ScreenUnlocker.unlockScreen()
        }
    }

    func updateStartAtLoginMenuState() {
        startAtLoginMenuItem?.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc
    func toggleStartAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            print("start at login failed:", error)
        }
        if SMAppService.mainApp.status == .requiresApproval {
            print("approve FaceUnlock in System Settings → General → Login Items")
        }
        updateStartAtLoginMenuState()
    }
}
