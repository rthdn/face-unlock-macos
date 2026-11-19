import AVFoundation
import SwiftUI

/// ขั้นของการ enroll ในหน้า Face: อยู่ได้ทีละค่าเดียว (แทน Bool หลายตัวที่อาจขัดกันเอง)
enum EnrollmentStage {
    case intro, scanning, finished
}

/// ความคืบหน้าของการ enroll ที่หน้า Face (EnrollmentView) อ่านไปแสดง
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

    // ทั้ง 3 ปุ่มกว้างเท่ากัน: ปรับที่นี่ที่เดียว
    let buttonWidth: CGFloat = 280

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                if progress.stage == .intro {
                    // ไม่ใช้ faceid: Apple สงวน symbol นั้นไว้ให้หมายถึง Face ID ของ Apple เท่านั้น
                    Image(systemName: "person.fill.viewfinder")
                        .font(.system(size: 100, weight: .ultraLight))
                        .foregroundStyle(.secondary)
                } else {
                    CameraPreview(captureSession: captureSession)
                        .frame(width: 200, height: 200)
                        .clipShape(Circle())
                }

                TickProgressRing(progressFraction: progress.progressFraction)
            }

            if progress.stage != .intro {
                Text("\(progress.collectedCount)/\(progress.requiredCount)")
                    .font(.title)
                    .monospacedDigit()
            }

            switch progress.stage {
            case .intro:
                VStack(spacing: 8) {
                    Text("Set Up Face Unlock")
                        .font(.title2.bold())
                    Text(
                        "Position your face in the circle, then slowly turn your head so the camera sees it from several angles."
                    )
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    // จำกัดความกว้าง ไม่ให้ข้อความยาวไปชิดขอบการ์ด
                    .frame(maxWidth: 320)
                }
            case .scanning:
                Text("Slowly turn your head")
                    .foregroundStyle(.secondary)
            case .finished:
                Text("Face enrolled")
                    .font(.title2.bold())
            }

            // เว้นระยะก่อนปุ่ม (ในการ์ดของ Form ความสูงไม่จำกัด จึงไม่ได้ดันปุ่มลงล่างสุด)
            Spacer()

            // ปุ่มเดียวกลางการ์ด เปลี่ยนตามขั้น Cancel / Done ผ่าน onClose (→ AppDelegate.cancelEnrollment)
            // หน้าแนะนำไม่มี Cancel: กล้องยังไม่เปิด ไม่มีอะไรต้องหยุด
            // ตอนสแกนเก็บ Cancel ไว้: กล้องเปิดอยู่ ต้องมีปุ่มหยุดที่เห็นชัด
            switch progress.stage {
            case .intro:
                Button(action: onStart) {
                    Text("Get Started")
                        .frame(maxWidth: buttonWidth)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                // ปุ่มมาตรฐานของ macOS ไม่มี hover: ใช้เคอร์เซอร์รูปมือบอกว่ากดได้
                .pointerStyle(.link)
                .keyboardShortcut(.defaultAction)
            case .scanning:
                Button(action: onClose) {
                    Text("Cancel")
                        .frame(maxWidth: buttonWidth)
                }
                .buttonStyle(.glass)
                .controlSize(.extraLarge)
                // ปุ่มมาตรฐานของ macOS ไม่มี hover: ใช้เคอร์เซอร์รูปมือบอกว่ากดได้
                .pointerStyle(.link)
                .keyboardShortcut(.cancelAction)
            case .finished:
                Button(action: onClose) {
                    Text("Done")
                        .frame(maxWidth: buttonWidth)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                // ปุ่มมาตรฐานของ macOS ไม่มี hover: ใช้เคอร์เซอร์รูปมือบอกว่ากดได้
                .pointerStyle(.link)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        // ไม่กำหนดขนาดตายตัวที่นี่: ขนาดมาจากการ์ดใน Form ของหน้า Face (SettingsView)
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
