import OpenDirectory

/// ผลการตรวจรหัสกับบัญชีเครื่อง
///
/// แยก "ผิด" กับ "ตรวจไม่ได้" ออกจากกัน เพราะต้องทำต่างกัน:
/// ผิด → ไม่บันทึก / ไม่พิมพ์, ตรวจไม่ได้ → ทำตามเดิม (ไม่ให้ระบบตรวจที่พังทำให้ปลดล็อกไม่ได้)
enum PasswordCheckResult {
    case correct
    case incorrect
    case couldNotCheck
}

/// ตรวจว่ารหัสตรงกับรหัส login ของผู้ใช้ปัจจุบัน (บัญชี local) โดยไม่ต้อง login
enum PasswordVerifier {
    static func check(_ password: String) -> PasswordCheckResult {
        do {
            let localNode: ODNode = try ODNode(
                session: ODSession.default(),
                type: ODNodeType(kODNodeTypeLocalNodes)
            )
            let userRecord: ODRecord = try localNode.record(
                withRecordType: kODRecordTypeUsers,
                name: NSUserName(),
                attributes: nil
            )
            // ไม่ throw = รหัสถูก
            try userRecord.verifyPassword(password)
            return .correct
        } catch let error as NSError where error.code == Int(kODErrorCredentialsInvalid.rawValue) {
            // kODErrorCredentialsInvalid (5000) เป็น UInt32 ส่วน NSError.code เป็น Int ต้องแปลงก่อนเทียบ
            return .incorrect
        } catch {
            // หา record ไม่เจอ / OpenDirectory error อื่นๆ
            return .couldNotCheck
        }
    }
}
