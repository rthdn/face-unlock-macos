import AVFoundation
import OSLog
@preconcurrency import Vision

/// เปิดกล้องในเครื่องและรับเฟรมวิดีโอบน `frameQueue`
///
/// ใส่ `@unchecked Sendable` ได้เพราะ state ที่แก้ค่าได้ทั้งหมด
/// ถูกอ่านและเขียนบน `frameQueue` เท่านั้น จึงไม่มีทางถูกแตะจากสอง thread พร้อมกัน
/// ถ้าเพิ่ม `var` ใหม่ในคลาสนี้ ต้องทำตามกฎเดียวกัน
final class CameraCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate,
    @unchecked Sendable
{
    let captureSession: AVCaptureSession = AVCaptureSession()

    let frameQueue: DispatchQueue = DispatchQueue(label: "camera.frames")

    let faceAnalyzer: FaceAnalyzer = FaceAnalyzer()

    func configure() {
        guard let cameraDevice: AVCaptureDevice = AVCaptureDevice.default(for: .video) else {
            Logger.camera.error("no camera found")
            return
        }
        do {
            let cameraInput: AVCaptureDeviceInput = try AVCaptureDeviceInput(device: cameraDevice)
            let videoOutput: AVCaptureVideoDataOutput = AVCaptureVideoDataOutput()
            videoOutput.setSampleBufferDelegate(self, queue: frameQueue)
            if captureSession.canAddInput(cameraInput) {
                captureSession.addInput(cameraInput)
            }
            if captureSession.canAddOutput(videoOutput) {
                captureSession.addOutput(videoOutput)
            }
        } catch {
            Logger.camera.error("camera setup failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func start() {
        frameQueue.async {
            self.faceAnalyzer.reset()
            // startRunning() จะรอจนกล้องพร้อม (~1 วินาที) จึงต้องรันนอก main thread
            self.captureSession.startRunning()
        }
    }

    func stop() {
        frameQueue.async {
            self.captureSession.stopRunning()
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        faceAnalyzer.analyze(sampleBuffer: sampleBuffer)
    }

    func setFaceEmbeddingModel(_ faceEmbeddingModel: VNCoreMLModel) {
        frameQueue.async {
            self.faceAnalyzer.faceEmbeddingModel = faceEmbeddingModel
        }
    }

    func setEmbeddingFrameInterval(_ frameInterval: Int) {
        frameQueue.async {
            self.faceAnalyzer.embeddingFrameInterval = frameInterval
        }
    }

    // ส่งให้ครั้งเดียวบน frameQueue เหมือน FaceNet (VNCoreMLModel ไม่ Sendable, main ไม่แตะอีก)
    func setAntiSpoofModels(_ antiSpoofModels: [AntiSpoofModel]) {
        frameQueue.async {
            self.faceAnalyzer.antiSpoofModels = antiSpoofModels
        }
    }
}
