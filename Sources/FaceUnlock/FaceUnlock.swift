import AppKit

@main
struct FaceUnlock {
    static func main() {
        // ให้ print ลงไฟล์ทันทีทีละบรรทัด (ตอนเปิดด้วย open --stdout ไม่งั้นข้อความค้างใน buffer)
        setvbuf(stdout, nil, _IOLBF, 0)
        let application: NSApplication = NSApplication.shared
        let delegate: AppDelegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
