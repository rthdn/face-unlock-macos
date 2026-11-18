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
        VStack(spacing: 24) {
            ZStack {
                // รางพื้นหลัง: วงเต็มสีจาง
                Circle()
                    .stroke(.secondary.opacity(0.2), lineWidth: 12)

                // ส่วนที่เก็บได้แล้ว: ตัดเส้นรอบวงตามสัดส่วน 0.0–1.0
                Circle()
                    .trim(from: 0, to: progress.progressFraction)
                    .stroke(.green, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    // trim เริ่มที่ 3 นาฬิกา หมุน -90° ให้เริ่มที่ 12 นาฬิกา
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut, value: progress.collectedCount)

                Text("\(progress.collectedCount)/\(progress.requiredCount)")
                    .font(.title)
                    .monospacedDigit()
            }
            .frame(width: 200, height: 200)

            Text(
                progress.isFinished
                    ? "Face enrolled"
                    : "Look at the camera and slowly turn your head"
            )
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .padding()
        .frame(width: 360, height: 420)
    }
}
