import AVFoundation
import SwiftUI

/// ขั้นของหน้าต่าง Enrollment: อยู่ได้ทีละค่าเดียว (แทน Bool หลายตัวที่อาจขัดกันเอง)
enum EnrollmentStage {
    case intro, scanning, finished
}

/// ความคืบหน้าของการ enroll ที่หน้าต่าง Enrollment อ่านไปแสดง
///
/// `@Observable`: SwiftUI วาดใหม่เองเมื่อค่าเปลี่ยน
/// `@MainActor`: อัปเดตจาก `AppDelegate` บน main actor เท่านั้น (ที่เดียวกับที่ SwiftUI อ่าน)
@Observable
@MainActor
final class EnrollmentProgress {
    var collectedCount: Int = 0
    let requiredCount: Int = 20
    var stage: EnrollmentStage = .intro

    /// 0.0–1.0 สำหรับวงแหวนความคืบหน้า
    var progressFraction: Double {
        return Double(collectedCount) / Double(requiredCount)
    }
}

struct EnrollmentView: View {
    let progress: EnrollmentProgress

    let captureSession: AVCaptureSession

    let onStart: () -> Void

    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                CameraPreview(captureSession: captureSession)
                    .frame(width: 200, height: 200)
                    .clipShape(Circle())

                TickProgressRing(progressFraction: progress.progressFraction)
            }

            // อยู่ใต้วงแหวน ไม่ทับภาพหน้าในกล้อง
            Text("\(progress.collectedCount)/\(progress.requiredCount)")
                .font(.title)
                .monospacedDigit()

            Text(
                progress.stage == .finished
                    ? "Face enrolled"
                    : "Look at the camera and slowly turn your head"
            )
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)

            // ดันปุ่มลงไปล่างสุดของหน้าต่างแบบ macOS
            Spacer()

            // ปุ่มเปลี่ยนตามขั้น: ปิดหน้าต่างทุกแบบผ่าน onClose (เก็บกวาดใน windowWillClose ที่เดียว)
            HStack {
                Spacer()
                switch progress.stage {
                case .intro:
                    Button("Cancel", action: onClose)
                        .keyboardShortcut(.cancelAction)
                    Button("Get Started", action: onStart)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                case .scanning:
                    Button("Cancel", action: onClose)
                        .keyboardShortcut(.cancelAction)
                case .finished:
                    Button("Done", action: onClose)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding()
        .frame(width: 400, height: 520)
    }
}

/// ภาพสดจากกล้องสำหรับ SwiftUI: ห่อ `AVCaptureVideoPreviewLayer` ไว้ใน `NSView`
///
/// ใช้ session ตัวเดียวกับ `CameraCapture` ไม่ได้เปิดกล้องเอง
/// กล้องติดเฉพาะตอน `CameraCapture.start()` เท่านั้น
struct CameraPreview: NSViewRepresentable {
    let captureSession: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let previewView: NSView = NSView()
        let previewLayer: AVCaptureVideoPreviewLayer = AVCaptureVideoPreviewLayer(
            session: captureSession
        )
        // เต็มกรอบโดยไม่บีบภาพ ส่วนที่ล้นถูกตัดออก
        previewLayer.videoGravity = .resizeAspectFill

        // สะท้อนภาพแบบกระจก เหมือน Photo Booth / FaceTime
        // ต้องปิดโหมดอัตโนมัติก่อน ไม่งั้นตั้ง isVideoMirrored จะ crash
        if let previewConnection: AVCaptureConnection = previewLayer.connection,
            previewConnection.isVideoMirroringSupported
        {
            previewConnection.automaticallyAdjustsVideoMirroring = false
            previewConnection.isVideoMirrored = true
        }
        
        // ตั้ง layer ก่อน wantsLayer: NSView จะใช้ layer นี้เป็นหลักและปรับขนาดตาม view เอง
        previewView.layer = previewLayer
        previewView.wantsLayer = true
        return previewView
    }

    // session ไม่เปลี่ยนหลังสร้าง ไม่ต้องอัปเดตอะไร
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// วงแหวนความคืบหน้าแบบขีด: ขีดที่ถึงแล้วเป็นสีเขียว ที่เหลือเป็นสีเทา
struct TickProgressRing: View {
    let progressFraction: Double
    let tickCount: Int = 60
    let ringRadius: CGFloat = 120

    var body: some View {
        ZStack {
            ForEach(0..<tickCount, id: \.self) { tickIndex in
                let tickFraction: Double = Double(tickIndex) / Double(tickCount)
                Capsule()
                    .fill(tickFraction < progressFraction ? Color.green : Color.gray.opacity(0.5))
                    .frame(width: 4, height: 16)
                    // ดันออกจากจุดกลางก่อน แล้วค่อยหมุน → หมุนรอบจุดกลางวง
                    .offset(y: -ringRadius)
                    .rotationEffect(.degrees(tickFraction * 360))
            }
        }
        .frame(width: ringRadius * 2 + 16, height: ringRadius * 2 + 16)
        .animation(.easeOut, value: progressFraction)
    }
}
