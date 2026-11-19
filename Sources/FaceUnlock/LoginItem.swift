import ServiceManagement

/// เปิดแอปเองตอน login ผ่าน `SMAppService.mainApp`
///
/// ค่าจริงอยู่ที่ระบบ (ผู้ใช้เปลี่ยนเองได้ใน System Settings → General → Login Items)
/// จึงอ่านจากระบบทุกครั้ง ไม่เก็บไว้ในแอป
enum LoginItem {
    /// computed property: ถามระบบใหม่ทุกครั้งที่อ่าน
    static var isEnabled: Bool {
        return SMAppService.mainApp.status == .enabled
    }

    /// macOS อาจให้ผู้ใช้กดอนุญาตใน System Settings ก่อน
    static var requiresApproval: Bool {
        return SMAppService.mainApp.status == .requiresApproval
    }

    static func setEnabled(_ shouldEnable: Bool) throws {
        if shouldEnable {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
