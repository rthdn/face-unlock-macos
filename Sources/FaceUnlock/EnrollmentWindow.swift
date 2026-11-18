import SwiftUI

/// ความคืบหน้าของการ enroll ที่หน้าต่าง Enrollment อ่านไปแสดง
///
/// `@Observable`: SwiftUI วาดใหม่เองเมื่อค่าเปลี่ยน
/// `@MainActor`: อัปเดตจาก `AppDelegate` บน main actor เท่านั้น (ที่เดียวกับที่ SwiftUI อ่าน)
@Observable
@MainActor
final class EnrollmentProgress {
    var collectedCount: Int = 0
    let requiredCount: Int = 20
    var isFinished: Bool = false

    /// 0.0–1.0 สำหรับวงแหวนความคืบหน้า
    var progressFraction: Double {
        return Double(collectedCount) / Double(requiredCount)
    }
}

struct EnrollmentView: View {
    let progress: EnrollmentProgress

    var body: some View {
        VStack {
            Text("\(progress.collectedCount)/\(progress.requiredCount)")
        }.frame(width: 360, height: 420)
    }
}
