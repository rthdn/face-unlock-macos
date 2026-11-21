import CoreML
import OSLog
import Vision

/// embedding หนึ่งตัวพร้อมมุมหัวตอนที่ได้มา (องศา, nil ถ้า Vision ไม่ให้มุม)
struct FaceSample: Sendable {
    let embedding: [Float]
    let yawDegrees: Double?
    let pitchDegrees: Double?
}

/// วิเคราะห์เฟรมจากกล้องด้วย Vision: หาใบหน้า มุมหัว จุดรอบตา และจับการกะพริบ
///
/// ถูกเรียกจาก `CameraCapture` บน `frameQueue` เท่านั้น
/// `var` ทุกตัวในคลาสนี้จึงต้องถูกแตะบน `frameQueue` อย่างเดียว (ตามกฎของ `CameraCapture`)
final class FaceAnalyzer {
    var areEyesClosed: Bool = false

    // เกณฑ์ได้จากการวัดจริง: ลืมตา EAR เฉลี่ย ~0.24–0.30, หลับตา ~0.11–0.13
    // ใช้สองเกณฑ์ (hysteresis) กันค่าที่แกว่งรอบเส้นเดียวถูกนับเป็นกะพริบซ้ำ
    // หรี่ตาแรงๆ (~0.15) จะถูกนับเป็นกะพริบ — ยอมรับได้ เพราะรูปถ่ายหรี่ตาไม่ได้เช่นกัน
    let eyesClosedThreshold: Double = 0.17
    let eyesOpenThreshold: Double = 0.22

    var onBlink: (@Sendable () -> Void)?

    var onFaceSample: (@Sendable (FaceSample) -> Void)?

    // ปกติทุก 10 เฟรม (~3/วิ); ตอน enroll ถี่ขึ้น จะได้เก็บแต่ละมุมทันตอนหันหัว
    var embeddingFrameInterval: Int = 10

    var faceEmbeddingModel: VNCoreMLModel?

    // ว่าง = ยังไม่ได้ copy โมเดล anti-spoof มาไว้ หรือโหลดไม่สำเร็จ: ข้ามไป ใช้การกะพริบอย่างเดียว
    var antiSpoofModels: [AntiSpoofModel] = []

    /// ความน่าจะเป็นว่าเป็นหน้าจริง (เฉลี่ยจาก 2 โมเดล) ส่งทุกเฟรมที่เจอหน้า
    var onAntiSpoofScore: (@Sendable (Float) -> Void)?

    var analyzedFrameCount: Int = 0

    func analyze(sampleBuffer: CMSampleBuffer) {
        analyzedFrameCount += 1

        guard let pixelBuffer: CVImageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        let pixelBufferWidth: Int = CVPixelBufferGetWidth(pixelBuffer)
        let pixelBufferHeight: Int = CVPixelBufferGetHeight(pixelBuffer)

        let imageSize: CGSize = CGSize(
            width: pixelBufferWidth,
            height: pixelBufferHeight
        )

        // revision 3 ให้มุมหัว (yaw / pitch) ส่วน landmarks request ไม่ให้ (yaw = 0, pitch = nil)
        // หาหน้าครั้งเดียว แล้วส่งให้ landmarks ใช้ต่อผ่าน inputFaceObservations
        let faceRectanglesRequest: VNDetectFaceRectanglesRequest = VNDetectFaceRectanglesRequest()
        faceRectanglesRequest.revision = VNDetectFaceRectanglesRequestRevision3
        let faceLandmarksRequest: VNDetectFaceLandmarksRequest = VNDetectFaceLandmarksRequest()

        let requestHandler: VNImageRequestHandler = VNImageRequestHandler(
            cmSampleBuffer: sampleBuffer,
            orientation: .up,
            options: [:]
        )

        do {
            try requestHandler.perform([faceRectanglesRequest])
            guard let faceRectangleObservation: VNFaceObservation = faceRectanglesRequest.results?.first else {
                return
            }
            faceLandmarksRequest.inputFaceObservations = [faceRectangleObservation]
            try requestHandler.perform([faceLandmarksRequest])
            let faceObservations: [VNFaceObservation] = faceLandmarksRequest.results ?? []

            guard let faceObservation: VNFaceObservation = faceObservations.first,
                let leftEyeRegion: VNFaceLandmarkRegion2D = faceObservation.landmarks?.leftEye,
                let rightEyeRegion: VNFaceLandmarkRegion2D = faceObservation.landmarks?.rightEye
            else {
                return
            }

            // ใช้ pointsInImage แทน normalizedPoints: normalizedPoints อิงกรอบใบหน้าที่ไม่ใช่จัตุรัส อัตราส่วนสูง/กว้างจะเพี้ยน
            let leftEyePoints: [CGPoint] = leftEyeRegion.pointsInImage(imageSize: imageSize)
            let rightEyePoints: [CGPoint] = rightEyeRegion.pointsInImage(imageSize: imageSize)
            let leftEyeAspectRatio: Double = eyeAspectRatio(eyePoints: leftEyePoints)
            let rightEyeAspectRatio: Double = eyeAspectRatio(eyePoints: rightEyePoints)
            let averageEyeAspectRatio: Double = (leftEyeAspectRatio + rightEyeAspectRatio) / 2

            if averageEyeAspectRatio < eyesClosedThreshold {
                areEyesClosed = true
            } else if averageEyeAspectRatio > eyesOpenThreshold && areEyesClosed {
                onBlink?()
                areEyesClosed = false
            }

            // anti-spoof ทุกเฟรม: โมเดลเล็กมาก (80×80) และ ScanDecision ต้องการผลติดกันหลายเฟรม
            if !antiSpoofModels.isEmpty, let realProbability: Float = antiSpoofRealProbability(
                requestHandler: requestHandler,
                faceBox: faceObservation.boundingBox,
                imageSize: imageSize
            ) {
                onAntiSpoofScore?(realProbability)
            }

            // โมเดล embedding หนักกว่าการหาจุดบนหน้ามาก จึงรันแค่ทุก embeddingFrameInterval เฟรม
            // ตรรกะกะพริบข้างบนยังทำงานทุกเฟรม
            // ข้ามเฟรมที่ตาปิด (embedding ต่างจากตอนลืมตา) และเฟรมที่หน้าเกินขอบภาพ
            // (Vision จะ error "region of interest is not within the normalized bounds" และหน้าที่ถูกตัดได้ embedding ที่ไม่ดี)
            let wholeImageBounds: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            guard analyzedFrameCount % embeddingFrameInterval == 0,
                !areEyesClosed,
                wholeImageBounds.contains(faceObservation.boundingBox),
                let faceEmbeddingModel: VNCoreMLModel = faceEmbeddingModel
            else {
                return
            }
            let embeddingRequest: VNCoreMLRequest = VNCoreMLRequest(model: faceEmbeddingModel)
            embeddingRequest.regionOfInterest = faceObservation.boundingBox
            embeddingRequest.imageCropAndScaleOption = .scaleFill
            try requestHandler.perform([embeddingRequest])

            guard
                let featureObservations: [VNCoreMLFeatureValueObservation] =
                    embeddingRequest.results as? [VNCoreMLFeatureValueObservation],
                let embeddingMultiArray: MLMultiArray =
                    featureObservations.first?.featureValue.multiArrayValue
            else {
                return
            }
            // output ของโมเดลเป็น Float16 (แปลงด้วย target macOS26) ใช้ MLShapedArray<Float> ตรงๆ จะ crash
            // อ่านทีละค่าผ่าน subscript แทน ซึ่งแปลงเป็น Float ให้ได้ทุกชนิดข้อมูล
            let faceEmbedding: [Float] = (0..<embeddingMultiArray.count).map { valueIndex in
                embeddingMultiArray[valueIndex].floatValue
            }
            // มุมหัวมาจากผลของ revision 3 (radian → องศา)
            let faceSample: FaceSample = FaceSample(
                embedding: faceEmbedding,
                yawDegrees: faceRectangleObservation.yaw.map { yaw in yaw.doubleValue * 180 / .pi },
                pitchDegrees: faceRectangleObservation.pitch.map { pitch in pitch.doubleValue * 180 / .pi }
            )
            onFaceSample?(faceSample)
        } catch {
            Logger.camera.error("vision request failed: \(error.localizedDescription, privacy: .public)")
            return
        }
    }

    /// รัน 2 โมเดล anti-spoof บนภาพที่ crop รอบหน้า (×2.7 และ ×4.0) แล้วเฉลี่ยความน่าจะเป็นว่าเป็นหน้าจริง
    ///
    /// crop ด้วย `regionOfInterest` (พิกัด normalized แบบ Vision) + `.scaleFill` (ย่อเป็น 80×80 ไม่รักษาสัดส่วน
    /// เหมือน cv2.resize ของต้นฉบับ). Vision แปลงสีเป็น BGR ให้เองตามที่โมเดลประกาศไว้
    func antiSpoofRealProbability(
        requestHandler: VNImageRequestHandler,
        faceBox normalizedFaceBox: CGRect,
        imageSize: CGSize
    ) -> Float? {
        let faceBoxInPixels: CGRect = VNImageRectForNormalizedRect(
            normalizedFaceBox, Int(imageSize.width), Int(imageSize.height))
        var requests: [VNCoreMLRequest] = []
        for antiSpoofModel in antiSpoofModels {
            let cropInPixels: CGRect = AntiSpoofModel.cropRect(
                faceBox: faceBoxInPixels,
                imageSize: imageSize,
                cropScale: antiSpoofModel.cropScale
            )
            let normalizedCrop: CGRect = VNNormalizedRectForImageRect(
                cropInPixels, Int(imageSize.width), Int(imageSize.height))
            // กันค่าทศนิยมเกินขอบนิดเดียว (Vision error 14 ถ้า regionOfInterest ไม่อยู่ใน 0–1)
            let clampedCrop: CGRect = normalizedCrop.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !clampedCrop.isEmpty else {
                return nil
            }
            let request: VNCoreMLRequest = VNCoreMLRequest(model: antiSpoofModel.visionModel)
            request.regionOfInterest = clampedCrop
            request.imageCropAndScaleOption = .scaleFill
            requests.append(request)
        }
        do {
            try requestHandler.perform(requests)
        } catch {
            Logger.camera.error("anti-spoof request failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        var summedRealProbability: Float = 0
        for request in requests {
            guard
                let featureObservations: [VNCoreMLFeatureValueObservation] =
                    request.results as? [VNCoreMLFeatureValueObservation],
                let probabilities: MLMultiArray = featureObservations.first?.featureValue.multiArrayValue,
                probabilities.count >= 2
            else {
                return nil
            }
            // output เป็น Float16: อ่านผ่าน subscript (MLShapedArray<Float> จะ crash แบบเดียวกับ FaceNet)
            summedRealProbability += probabilities[1].floatValue
        }
        return summedRealProbability / Float(requests.count)
    }

    /// EAR แบบกล่องครอบ: (y สูงสุด − y ต่ำสุด) ÷ (x สูงสุด − x ต่ำสุด)
    /// ไม่ใช้สูตร 6 จุดต้นฉบับ เพราะ Apple ไม่ได้ระบุลำดับจุดรอบตาของ Vision
    func eyeAspectRatio(eyePoints: [CGPoint]) -> Double {
        let xValues: [CGFloat] = eyePoints.map { point in point.x }
        let yValues: [CGFloat] = eyePoints.map { point in point.y }
        guard
            let minXValue: CGFloat = xValues.min(),
            let maxXValue: CGFloat = xValues.max(),
            let minYValue: CGFloat = yValues.min(),
            let maxYValue: CGFloat = yValues.max()
        else {
            return 0
        }
        let width: CGFloat = maxXValue - minXValue
        let height: CGFloat = maxYValue - minYValue
        if width == 0 {
            return 0
        }
        return Double(height / width)
    }

    /// ล้างสถานะก่อนเริ่มสแกนรอบใหม่ ไม่งั้นถ้ารอบก่อนจบตอนตาปิด
    /// เฟรมแรกที่ตาลืมจะถูกนับเป็นกะพริบทั้งที่ไม่ได้กะพริบ
    func reset() {
        areEyesClosed = false
        analyzedFrameCount = 0
    }
}
