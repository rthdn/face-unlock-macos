import AppKit
import OSLog
import SwiftUI
@preconcurrency import Vision

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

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

    var scanDecision: ScanDecision = ScanDecision()

    var startAtLoginMenuItem: NSMenuItem?

    let enrollmentProgress: EnrollmentProgress = EnrollmentProgress()

    var enrollmentWindow: NSWindow?

    var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        wakeMonitor.onLockedWake = { [weak self] in
            guard let self: AppDelegate else { return }
            if !self.isScanning {
                self.isScanning = true
                self.resetScanDecision()
                Logger.scan.notice("start scan")
                do {
                    let loadedFaceProfile: FaceProfile? = try FaceProfileStore.load()
                    if loadedFaceProfile == nil {
                        Logger.scan.error("no face enrolled")
                    }
                    // embedding จากโมเดลคนละตัวเทียบกันไม่ได้ ต้อง enroll ใหม่
                    if let loadedFaceProfile: FaceProfile = loadedFaceProfile,
                        loadedFaceProfile.modelName != FaceEmbeddingModel.modelName
                    {
                        Logger.scan.error("face profile is from another model, enroll again")
                        self.enrolledFaceProfile = nil
                    } else {
                        self.enrolledFaceProfile = loadedFaceProfile
                    }
                } catch {
                    Logger.scan.error(
                        "profile load failed: \(error.localizedDescription, privacy: .public)")
                    self.enrolledFaceProfile = nil
                }
                self.cameraCapture.start()
                self.scanTimeoutTask = Task { [weak self] in
                    do {
                        try await Task.sleep(for: .seconds(10))
                    } catch { return }
                    guard let self: AppDelegate else { return }
                    self.finishScan()
                    Logger.scan.notice("scan timed out")
                }
            }
        }
        wakeMonitor.onUnlock = { [weak self] in
            guard let self: AppDelegate else { return }
            if self.isScanning {
                self.finishScan()
                Logger.scan.notice("stop scan")
            }
        }
        cameraCapture.faceAnalyzer.onBlink = { [weak self] in
            Task { @MainActor in
                guard let self: AppDelegate else { return }
                if self.isScanning {
                    self.scanDecision.recordBlink()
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
                    self.scanDecision.recordMatchScore(matchScore)
                    self.evaluateScanResult()
                    return
                }
                if !self.isEnrolling {
                    return
                }
                self.enrollmentEmbeddings.append(faceEmbedding)
                self.enrollmentProgress.collectedCount = self.enrollmentEmbeddings.count
                Logger.enrollment.info(
                    "enrolled \(self.enrollmentEmbeddings.count)/\(self.enrollmentProgress.requiredCount)"
                )
                if self.enrollmentEmbeddings.count == self.enrollmentProgress.requiredCount {
                    self.cameraCapture.stop()
                    self.isEnrolling = false
                    let faceProfile: FaceProfile = FaceProfile(
                        modelName: FaceEmbeddingModel.modelName,
                        createdAt: Date(),
                        embeddings: self.enrollmentEmbeddings
                    )
                    do {
                        try FaceProfileStore.save(faceProfile)
                        self.enrollmentProgress.stage = .finished
                        Logger.enrollment.notice("enrollment saved")
                    } catch {
                        Logger.enrollment.error(
                            "enrollment save failed: \(error.localizedDescription, privacy: .public)"
                        )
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
                Logger.app.error(
                    "model load failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        cameraCapture.configure()
        wakeMonitor.start()
        if let button: NSStatusBarButton = statusBarItem.button,
            let icon: NSImage = NSImage(
                systemSymbolName: "person.fill.viewfinder", accessibilityDescription: "Face Unlock")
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

        let settingsMenuItem: NSMenuItem = NSMenuItem(
            title: "Settings",
            action: #selector(showSettings),
            keyEquivalent: ","
        )
        settingsMenuItem.target = self
        menu.addItem(settingsMenuItem)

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
            Logger.enrollment.notice("enrollment skipped: already scanning or enrolling")
            return
        }
        if enrollmentWindow == nil {
            let window: NSWindow = NSWindow(
                contentRect: NSRect(
                    x: 0,
                    y: 0,
                    width: 400,
                    height: 520
                ),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "Enroll Face"
            window.contentView = NSHostingView(
                rootView: EnrollmentView(
                    progress: enrollmentProgress,
                    captureSession: cameraCapture.captureSession,
                    onStart: { [weak self] in self?.beginEnrollmentCapture() },
                    onClose: { [weak self] in self?.enrollmentWindow?.close() }
                )
                // ขนาดกำหนดที่นี่ ไม่ใช่ใน EnrollmentView (หน้า Face ใน Settings ใช้ขนาดอื่น)
                .frame(width: 400, height: 520)
            )
            // หน้าต่างที่สร้างด้วยโค้ดจะถูกคืนหน่วยความจำเองเมื่อกดปิด (ค่าเริ่มต้น true)
            window.isReleasedWhenClosed = false
            // ให้ windowWillClose ถูกเรียกทุกครั้งที่หน้าต่างปิด (ปุ่มแดง / Cancel / Done)
            // ถ้าลืมบรรทัดนี้ จะไม่มี error แต่ windowWillClose จะไม่ถูกเรียกเลย
            window.delegate = self
            window.center()
            enrollmentWindow = window
        }
        // แอปเป็น .accessory (ไม่มี Dock): ต้อง activate ก่อน ไม่งั้นหน้าต่างไปอยู่หลังแอปอื่น
        NSApp.activate()
        enrollmentWindow?.makeKeyAndOrderFront(nil)
        // แค่เปิดหน้าแนะนำ: กล้องยังไม่เปิดจนกว่าจะกด Get Started (beginEnrollmentCapture)
        enrollmentProgress.collectedCount = 0
        enrollmentProgress.stage = .intro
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
            Logger.app.error("empty password, not saved")
            return
        }
        // ห้าม print รหัส: error ของ Keychain มีแค่รหัส
        do {
            try PasswordStore.save(password: passwordField.stringValue)
            Logger.app.notice("password saved")
        } catch {
            Logger.app.error(
                "password save failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func resetScanDecision() {
        scanDecision = ScanDecision()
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
        if scanDecision.isPassed {
            Logger.scan.notice("PASS")
            finishScan()
            ScreenUnlocker.unlockScreen()
        }
    }

    func updateStartAtLoginMenuState() {
        startAtLoginMenuItem?.state = LoginItem.isEnabled ? .on : .off
    }

    @objc
    func toggleStartAtLogin() {
        do {
            // สลับเป็นค่าตรงข้ามกับตอนนี้: ครอบคลุมทั้งเปิดและปิด
            try LoginItem.setEnabled(!LoginItem.isEnabled)
        } catch {
            Logger.app.error(
                "start at login failed: \(error.localizedDescription, privacy: .public)")
        }
        if LoginItem.requiresApproval {
            Logger.app.notice("approve FaceUnlock in System Settings → General → Login Items")
        }
        updateStartAtLoginMenuState()
    }

    /// ที่เดียวที่เลิก enroll กลางทาง: Cancel / เปลี่ยนหน้าใน Settings / ปิดหน้าต่างใดก็ได้
    /// ยังไม่ครบ = ยกเลิก → ปิดกล้อง ทิ้ง embedding ห้าม save
    /// ครบแล้ว (Done) หรือยังอยู่หน้าแนะนำ → isEnrolling เป็น false อยู่แล้ว
    /// ถูกเรียกซ้ำได้ (เช่น windowWillClose + onDisappear): ครั้งที่สองไม่มีอะไรเกิด
    func cancelEnrollment() {
        if isEnrolling {
            cameraCapture.stop()
            isEnrolling = false
            enrollmentEmbeddings.removeAll()
            Logger.enrollment.notice("enrollment cancelled")
        }
        // กลับหน้าแนะนำเสมอ (รวมกรณีกด Done หลังครบ)
        enrollmentProgress.collectedCount = 0
        enrollmentProgress.stage = .intro
    }

    /// ปิดหน้าต่าง Enrollment หรือ Settings (ทั้งคู่ตั้ง delegate = self)
    func windowWillClose(_ notification: Notification) {
        cancelEnrollment()
    }

    /// ปุ่ม Get Started: เปิดกล้องและเริ่มเก็บ embedding
    /// stage เป็น .finished ตอน save สำเร็จใน onFaceEmbedding เท่านั้น ไม่ใช่ที่นี่
    func beginEnrollmentCapture() {
        if isScanning || isEnrolling {
            Logger.enrollment.notice("enrollment skipped: already scanning or enrolling")
            return
        }
        isEnrolling = true
        enrollmentEmbeddings.removeAll()
        enrollmentProgress.collectedCount = 0
        enrollmentProgress.stage = .scanning
        cameraCapture.start()
        Logger.enrollment.notice("enrolling: look at the camera and slowly turn your head")
    }

    @objc
    func showSettings() {
        // สร้างครั้งเดียว เก็บไว้ใน settingsWindow: กดเมนูซ้ำจะเรียกหน้าต่างเดิมขึ้นมา ไม่ซ้อนหน้าต่างใหม่
        if settingsWindow == nil {
            let window: NSWindow = NSWindow(
                contentRect: NSRect(
                    x: 0,
                    y: 0,
                    width: 600,
                    height: 560
                ),
                // fullSizeContentView: sidebar ยาวขึ้นไปถึงแถบหัวหน้าต่างแบบ System Settings
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = "Settings"
            window.contentView = NSHostingView(
                rootView: SettingsView(
                    enrollmentProgress: enrollmentProgress,
                    captureSession: cameraCapture.captureSession,
                    onStartEnrollment: { [weak self] in self?.beginEnrollmentCapture() },
                    // ในหน้า Settings: Cancel / Done ไม่ปิดหน้าต่าง แค่หยุดแล้วกลับหน้าแนะนำ
                    onFinishEnrollment: { [weak self] in self?.cancelEnrollment() }
                )
            )
            // ปิดหน้าต่าง Settings ระหว่างสแกน → windowWillClose → cancelEnrollment
            window.delegate = self
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
