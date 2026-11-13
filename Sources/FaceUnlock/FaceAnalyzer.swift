import CoreML
import Vision

/// วิเคราะห์เฟรมจากกล้องด้วย Vision: หาใบหน้า จุดรอบตา และจับการกะพริบ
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

    var faceEmbeddingModel: VNCoreMLModel?

    var analyzedFrameCount: Int = 0

    // ชั่วคราว (ทดสอบ): embedding แรกของการสแกน ใช้เทียบกับเฟรมต่อๆ ไป จนกว่าจะมี enrollment
    var referenceEmbedding: [Float]?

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

        let faceLandmarksRequest: VNDetectFaceLandmarksRequest = VNDetectFaceLandmarksRequest()

        let requestHandler: VNImageRequestHandler = VNImageRequestHandler(
            cmSampleBuffer: sampleBuffer,
            orientation: .up,
            options: [:]
        )

        do {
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

            // โมเดล embedding หนักกว่าการหาจุดบนหน้ามาก จึงรันแค่ทุก 10 เฟรม (~3 ครั้ง/วินาที)
            // ตรรกะกะพริบข้างบนยังทำงานทุกเฟรม
            // ข้ามเฟรมที่ตาปิด (embedding ต่างจากตอนลืมตา) และเฟรมที่หน้าเกินขอบภาพ
            // (Vision จะ error "region of interest is not within the normalized bounds" และหน้าที่ถูกตัดได้ embedding ที่ไม่ดี)
            let wholeImageBounds: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            guard analyzedFrameCount % 10 == 0,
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

            // ชั่วคราว (ทดสอบ): เก็บ embedding แรกเป็นตัวอ้างอิง แล้ว print ความคล้ายของครั้งต่อๆ ไป
            // ทั้งคู่ยาว 1 อยู่แล้ว ผลคูณจุด (dot product) จึงเท่ากับ cosine similarity
            guard let referenceEmbedding: [Float] = referenceEmbedding else {
                referenceEmbedding = faceEmbedding
                print("reference embedding saved, values:", faceEmbedding.count)
                return
            }
            let cosineSimilarity: Float = zip(referenceEmbedding, faceEmbedding)
                .reduce(0) { partialSum, valuePair in partialSum + valuePair.0 * valuePair.1 }
            print("similarity to reference:", cosineSimilarity)
        } catch {
            print(error)
            return
        }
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
        referenceEmbedding = nil
    }
}
