import OSLog

/// Logger ของแอปแยกตามเรื่อง ใช้แทน print
///
/// ไปที่ Unified Log ของ macOS (ไม่ใช่ stdout): ดูย้อนหลังได้แม้แอปเปิดเองตอน login
/// ดูสด:   log stream --predicate 'subsystem == "com.rthdn.FaceUnlock"' --level info
/// ย้อนหลัง: log show --predicate 'subsystem == "com.rthdn.FaceUnlock"' --last 10m --info
///
/// ค่าที่แทรกในข้อความ (เช่น `\(error)`) จะขึ้นเป็น `<private>` โดยค่าเริ่มต้น
/// ใส่ `privacy: .public` ได้เฉพาะข้อมูลที่ไม่อ่อนไหว
/// ห้าม log embedding / FaceProfile / password ไม่ว่าจะ privacy แบบไหน
extension Logger {
    private static let subsystem: String = "com.rthdn.FaceUnlock"

    /// เปิดแอป, โหลดโมเดล, หน้าต่าง Settings (password, start at login)
    static let app: Logger = Logger(subsystem: subsystem, category: "app")

    /// สแกนตอนปลุกเครื่อง: start / PASS / timed out / stop / โหลดโปรไฟล์
    static let scan: Logger = Logger(subsystem: subsystem, category: "scan")

    /// การ enroll: ความคืบหน้า / saved / cancelled
    static let enrollment: Logger = Logger(subsystem: subsystem, category: "enrollment")

    /// กล้องและ Vision
    static let camera: Logger = Logger(subsystem: subsystem, category: "camera")

    /// พิมพ์รหัสบนหน้าจอล็อก: ทุกเหตุผลที่ปลดล็อกไม่ได้
    static let unlock: Logger = Logger(subsystem: subsystem, category: "unlock")
}
