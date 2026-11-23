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

    // enroll แบบ iPhone: เก็บ embedding ตามทิศที่หันหัว จนครบรอบวง
    var enrollmentCoverage: EnrollmentCoverage = EnrollmentCoverage()

    var enrolledFaceProfile: FaceProfile?

    var scanDecision: ScanDecision = ScanDecision()

    let enrollmentProgress: EnrollmentProgress = EnrollmentProgress()

    var settingsWindow: NSWindow?

    // เวลาที่เปิดแอปซ้ำ (Spotlight / Applications) ล่าสุด: ใช้จับจังหวะที่ macOS เลื่อนจอเองหลังจากนั้น
    var lastReopenDate: Date?

    var activeSpaceObserver: NSObjectProtocol?

    // เรียนรู้หน้าเพิ่มหลังปลดล็อกด้วยรหัส (ดูกติกาใน AdaptiveLearning)
    var adaptiveLearning: AdaptiveLearning = AdaptiveLearning()

    func applicationDidFinishLaunching(_ notification: Notification) {
        wakeMonitor.onLockedWake = { [weak self] in
            guard let self: AppDelegate else { return }
            if !self.isScanning {
                self.isScanning = true
                self.resetScanDecision()
                self.adaptiveLearning.startScan(now: Date())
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
                self.cameraCapture.setEmbeddingFrameInterval(10)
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
            // ปลดล็อกโดยไม่ใช่เพราะหน้าผ่าน (PASS ล้าง candidate ไปแล้ว): ถ้าเพิ่งมีหน้า "เกือบผ่าน"
            // ก่อนหน้านี้ แปลว่าเจ้าของพิมพ์รหัส/Touch ID เอง → เก็บหน้านั้นเพิ่ม
            self.learnFromPasswordUnlock()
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
        cameraCapture.faceAnalyzer.onAntiSpoofScore = { [weak self] realProbability in
            Task { @MainActor in
                guard let self: AppDelegate else { return }
                // นับเฉพาะตอนสแกน (ตอน enroll ไม่เกี่ยว)
                if self.isScanning {
                    self.scanDecision.recordAntiSpoofScore(realProbability)
                    self.evaluateScanResult()
                }
            }
        }
        cameraCapture.faceAnalyzer.onFaceSample = { [weak self] faceSample in
            Task { @MainActor in
                guard let self: AppDelegate else { return }
                let faceEmbedding: [Float] = faceSample.embedding
                if self.isScanning {
                    guard let enrolledFaceProfile: FaceProfile = self.enrolledFaceProfile else {
                        return
                    }
                    let matchScore: Float = enrolledFaceProfile.highestSimilarity(to: faceEmbedding)
                    self.scanDecision.recordMatchScore(matchScore)
                    self.adaptiveLearning.consider(
                        embedding: faceEmbedding,
                        matchScore: matchScore,
                        matchThreshold: self.scanDecision.matchScoreThreshold,
                        isAntiSpoofConfidentlyReal: self.scanDecision.isRecentAntiSpoofConfidentlyReal,
                        now: Date()
                    )
                    self.evaluateScanResult()
                    return
                }
                if !self.isEnrolling {
                    return
                }
                // ไม่มีมุมหัว (Vision ไม่ให้) ใช้ไม่ได้: ไม่รู้ว่าเป็นทิศไหน
                guard let yawDegrees: Double = faceSample.yawDegrees,
                    let pitchDegrees: Double = faceSample.pitchDegrees
                else {
                    return
                }
                let isRecorded: Bool = self.enrollmentCoverage.record(
                    embedding: faceEmbedding,
                    yawDegrees: yawDegrees,
                    pitchDegrees: pitchDegrees
                )
                if !isRecorded {
                    return
                }
                self.enrollmentProgress.coveredSectors = self.enrollmentCoverage.coveredSectors
                self.enrollmentProgress.instruction = self.enrollmentCoverage.instruction
                Logger.enrollment.info(
                    "enrolled \(self.enrollmentCoverage.coveredSectors.count)/\(self.enrollmentCoverage.sectorCount) directions"
                )
                if self.enrollmentCoverage.isComplete {
                    self.cameraCapture.stop()
                    self.isEnrolling = false
                    let faceProfile: FaceProfile = FaceProfile(
                        modelName: FaceEmbeddingModel.modelName,
                        createdAt: Date(),
                        embeddings: self.enrollmentCoverage.allEmbeddings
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
                    self.enrollmentCoverage = EnrollmentCoverage()
                    self.cameraCapture.setEmbeddingFrameInterval(10)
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
            // ไม่มีโมเดล anti-spoof ก็ยังปลดล็อกได้ด้วยการกะพริบตา จึงแยก do/catch จาก FaceNet
            do {
                let antiSpoofModels: [AntiSpoofModel] = try await AntiSpoofModel.loadAll()
                self.cameraCapture.setAntiSpoofModels(antiSpoofModels)
            } catch {
                Logger.app.error(
                    "anti-spoof model load failed, blink only: \(error.localizedDescription, privacy: .public)")
            }
        }
        cameraCapture.configure()
        wakeMonitor.start()
        // เปิดจาก Spotlight ตอนอยู่ในแอปเต็มจอ: แอปเปิดหน้าต่างก่อน แล้ว macOS ค่อยเลื่อนจอไป desktop
        // หน้าต่างจึงค้างอยู่หน้าเดิม → ถ้า desktop เปลี่ยนภายใน 2 วิหลังเปิดซ้ำ ให้ย้ายหน้าต่างตามมา
        // จำกัดเวลาไว้ ไม่งั้นทุกครั้งที่ผู้ใช้สลับ desktop เอง หน้าต่างจะตามไปด้วย
        activeSpaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main,
            using: { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.bringSettingsWindowToActiveSpaceAfterReopen()
                }
            }
        )
        if let button: NSStatusBarButton = statusBarItem.button,
            let icon: NSImage = NSImage(
                systemSymbolName: "person.fill.viewfinder", accessibilityDescription: "Face Unlock")
        {
            button.image = icon
        }
        let menu: NSMenu = NSMenu()

        // เมนูบนแถบเมนู: เปิดผ่านทางเดียวกับ Spotlight (เลื่อนจอไป desktop ถ้าอยู่ในแอปเต็มจอ)
        let settingsMenuItem: NSMenuItem = NSMenuItem(
            title: "Settings",
            action: #selector(openSettingsLikeSpotlight),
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
        NSApp.mainMenu = makeMainMenu()
    }

    /// เมนูแอปมุมซ้ายบน: เห็นเฉพาะตอนหน้าต่าง Settings เปิด (activation policy เป็น .regular)
    /// มีเมนู Edit ด้วย ไม่งั้น ⌘V / ⌘C / ⌘A ใช้ในช่องรหัสผ่านไม่ได้
    func makeMainMenu() -> NSMenu {
        let mainMenu: NSMenu = NSMenu()

        // เมนูแรกคือเมนูชื่อแอป (macOS ใช้ชื่อแอปเป็นหัวข้อเอง)
        let applicationMenu: NSMenu = NSMenu()
        let settingsMenuItem: NSMenuItem = NSMenuItem(
            title: "Settings…",
            action: #selector(showSettings),
            keyEquivalent: ","
        )
        settingsMenuItem.target = self
        applicationMenu.addItem(settingsMenuItem)
        applicationMenu.addItem(NSMenuItem.separator())
        let quitMenuItem: NSMenuItem = NSMenuItem(
            title: "Quit FaceUnlock",
            action: #selector(quitApplication),
            keyEquivalent: "q"
        )
        quitMenuItem.target = self
        applicationMenu.addItem(quitMenuItem)
        let applicationMenuItem: NSMenuItem = NSMenuItem()
        applicationMenuItem.submenu = applicationMenu
        mainMenu.addItem(applicationMenuItem)

        // target เป็น nil: ส่งไปที่ช่องที่กำลังพิมพ์อยู่ (first responder) เอง
        let editMenu: NSMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        let editMenuItem: NSMenuItem = NSMenuItem()
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenu: NSMenu = NSMenu(title: "Window")
        windowMenu.addItem(
            NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenu.addItem(
            NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        let windowMenuItem: NSMenuItem = NSMenuItem()
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        return mainMenu
    }

    /// เปิดแอปซ้ำ (Spotlight / Applications / `open`) ตอนที่รันอยู่แล้ว → เปิดหน้าต่าง Settings
    /// ทางเดียวที่เข้า Settings ได้ ถ้าผู้ใช้ซ่อนไอคอนแถบเมนูใน System Settings → Menu Bar
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        lastReopenDate = Date()
        showSettings()
        return true
    }

    /// Settings จากแถบเมนู: ให้ macOS "เปิดแอปนี้ซ้ำ" เหมือนกด Enter ใน Spotlight
    /// ระบบจะเลื่อนจอไป desktop (ถ้าอยู่ในแอปเต็มจอ) แล้วเรียก applicationShouldHandleReopen → showSettings
    /// เรียก showSettings ตรงๆ หน้าต่างจะขึ้นทับแอปเต็มจอแทน (ทดสอบแล้ว)
    /// ถ้าเปิดไม่ได้ (เช่นรันจาก swift run ไม่มี app bundle) ใช้ showSettings ตรงๆ แทน
    @objc
    func openSettingsLikeSpotlight() {
        let openConfiguration: NSWorkspace.OpenConfiguration = NSWorkspace.OpenConfiguration()
        openConfiguration.activates = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: openConfiguration) {
            _, error in
            if let error: Error = error {
                Logger.app.error("reopen for settings failed: \(error.localizedDescription, privacy: .public)")
                Task { @MainActor [weak self] in
                    self?.showSettings()
                }
            }
        }
    }

    func bringSettingsWindowToActiveSpaceAfterReopen() {
        guard let lastReopenDate: Date = lastReopenDate,
            Date().timeIntervalSince(lastReopenDate) < 2,
            let settingsWindow: NSWindow = settingsWindow,
            settingsWindow.isVisible,
            !settingsWindow.isOnActiveSpace
        else {
            return
        }
        // ใช้ครั้งเดียวต่อการเปิดซ้ำหนึ่งครั้ง
        self.lastReopenDate = nil
        // collectionBehavior = .moveToActiveSpace: makeKeyAndOrderFront ย้ายหน้าต่างมา desktop ปัจจุบัน
        NSApp.activate()
        settingsWindow.makeKeyAndOrderFront(nil)
    }

    @objc
    func quitApplication() {
        NSApplication.shared.terminate(nil)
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

    func learnFromPasswordUnlock() {
        guard let embeddingToLearn: [Float] = adaptiveLearning.embeddingToLearn(atUnlock: Date()) else {
            return
        }
        do {
            let learnedCount: Int? = try FaceProfileStore.addLearnedEmbedding(
                embeddingToLearn,
                maximumCount: adaptiveLearning.maximumLearnedCount
            )
            if let learnedCount: Int = learnedCount {
                Logger.scan.notice("learned a new appearance after a password unlock (\(learnedCount) kept)")
            }
        } catch {
            Logger.scan.error(
                "learning a new appearance failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func evaluateScanResult() {
        if scanDecision.isPassed {
            // บอกว่าผ่านด่าน liveness ทางไหน (ไว้ดูว่า anti-spoof ทำงานจริงไหม)
            let livenessPath: String = scanDecision.hasBlinkedWhileMatched ? "blink" : "anti-spoof"
            Logger.scan.notice("PASS (\(livenessPath, privacy: .public))")
            // ผ่านด้วยหน้า: ไม่เรียนรู้จากรอบนี้ (คนอื่นที่หลุดผ่านได้ จะไม่ทำให้โปรไฟล์เอียงตามเขา)
            adaptiveLearning.discardCandidate()
            finishScan()
            ScreenUnlocker.unlockScreen()
        }
    }

    /// ที่เดียวที่เลิก enroll กลางทาง: Cancel / เปลี่ยนหน้าใน Settings / ปิดหน้าต่างใดก็ได้
    /// ยังไม่ครบ = ยกเลิก → ปิดกล้อง ทิ้ง embedding ห้าม save
    /// ครบแล้ว (Done) หรือยังอยู่หน้าแนะนำ → isEnrolling เป็น false อยู่แล้ว
    /// ถูกเรียกซ้ำได้ (เช่น windowWillClose + onDisappear): ครั้งที่สองไม่มีอะไรเกิด
    func cancelEnrollment() {
        if isEnrolling {
            cameraCapture.stop()
            isEnrolling = false
            enrollmentCoverage = EnrollmentCoverage()
            cameraCapture.setEmbeddingFrameInterval(10)
            Logger.enrollment.notice("enrollment cancelled")
        }
        // กลับหน้าแนะนำเสมอ (รวมกรณีกด Done หลังครบ)
        enrollmentProgress.coveredSectors = []
        enrollmentProgress.stage = .intro
    }

    /// ปิดหน้าต่าง Settings (ตั้ง delegate = self ใน showSettings): หยุด enroll ถ้ายังสแกนอยู่
    func windowWillClose(_ notification: Notification) {
        cancelEnrollment()
        // กลับเป็นแอปแถบเมนู: ไอคอนใน Dock และเมนูแอปมุมซ้ายบนหายไป
        NSApp.setActivationPolicy(.accessory)
    }

    /// หุบหน้าต่าง Settings ลง Dock: ไม่เรียก windowWillClose / onDisappear
    /// ถ้าไม่หยุดตรงนี้ กล้องจะสแกนต่อทั้งที่มองไม่เห็น และอาจ save ทับโปรไฟล์ (ทดสอบแล้ว: ไฟกล้องยังติด)
    func windowWillMiniaturize(_ notification: Notification) {
        cancelEnrollment()
    }

    /// ปุ่ม Get Started: เปิดกล้องและเริ่มเก็บ embedding
    /// stage เป็น .finished ตอน save สำเร็จใน onFaceSample เท่านั้น ไม่ใช่ที่นี่
    func beginEnrollmentCapture() {
        if isScanning || isEnrolling {
            Logger.enrollment.notice("enrollment skipped: already scanning or enrolling")
            return
        }
        isEnrolling = true
        enrollmentCoverage = EnrollmentCoverage()
        enrollmentProgress.coveredSectors = []
        enrollmentProgress.instruction = enrollmentCoverage.instruction
        enrollmentProgress.stage = .scanning
        // ถี่ขึ้นตอน enroll: เก็บแต่ละมุมทันตอนหันหัว
        cameraCapture.setEmbeddingFrameInterval(3)
        cameraCapture.start()
        Logger.enrollment.notice("enrolling: look straight at the camera, then move your head in a circle")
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
                // miniaturizable: ปุ่มเหลือง (หุบลง Dock) ไม่ใส่ resizable: ขนาดตายตัว ปุ่มเขียวจึงกดไม่ได้
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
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
            window.collectionBehavior = .moveToActiveSpace
            window.center()
            settingsWindow = window
        }
        // ระหว่างเปิด Settings ให้เป็นแอปปกติ: มีไอคอนใน Dock, ⌘Tab เห็น, มีเมนูแอปมุมซ้ายบน
        // ปิดหน้าต่างแล้วกลับเป็น .accessory ใน windowWillClose
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        // หุบอยู่ใน Dock: เรียกกลับขึ้นมาก่อน (makeKeyAndOrderFront อย่างเดียวไม่คืนหน้าต่างที่หุบ)
        if settingsWindow?.isMiniaturized == true {
            settingsWindow?.deminiaturize(nil)
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
