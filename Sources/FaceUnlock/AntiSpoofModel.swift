import CoreGraphics
import Vision

/// โมเดล anti-spoofing ของ Minivision 1 ตัว พร้อมขนาด crop ที่โมเดลนั้นถูกฝึกมา
///
/// แปลงด้วย `script/convert_antispoof.py`: input BGR ค่าดิบ 0–255 ขนาด 80×80, output `probabilities`
/// (softmax 3 คลาส, ตำแหน่ง 1 = หน้าจริง). ใช้ 2 ตัวคู่กันแล้วเฉลี่ยตำแหน่ง 1
struct AntiSpoofModel {
    let visionModel: VNCoreMLModel
    let cropScale: CGFloat

    /// ไฟล์ใน Application Support และ scale ที่คู่กัน (ห้ามสลับ: แต่ละโมเดลฝึกกับ crop ขนาดของตัวเอง)
    static let modelFiles: [(fileName: String, cropScale: CGFloat)] = [
        ("AntiSpoofScale27", 2.7),
        ("AntiSpoofScale40", 4.0),
    ]

    static func loadAll() async throws -> [AntiSpoofModel] {
        var loadedModels: [AntiSpoofModel] = []
        for modelFile in modelFiles {
            let visionModel: VNCoreMLModel = try await ModelLoader.loadVisionModel(named: modelFile.fileName)
            loadedModels.append(AntiSpoofModel(visionModel: visionModel, cropScale: modelFile.cropScale))
        }
        return loadedModels
    }

    /// กรอบที่จะ crop ให้โมเดล (หน่วย pixel) ตามวิธีของ Minivision (`CropImage._get_new_box`):
    /// ขยายกรอบหน้า × scale รอบจุดกลาง แต่ไม่ให้ใหญ่เกินภาพ และถ้าล้นขอบให้เลื่อนเข้ามา (ไม่เติมขอบ)
    ///
    /// ทุกขั้นสมมาตรในแนวตั้ง จึงใช้กับพิกัดของ Vision (จุดเริ่มซ้ายล่าง) ได้ตรงๆ
    static func cropRect(faceBox: CGRect, imageSize: CGSize, cropScale: CGFloat) -> CGRect {
        guard faceBox.width > 0, faceBox.height > 0 else {
            return .zero
        }
        let scale: CGFloat = min(
            (imageSize.height - 1) / faceBox.height,
            (imageSize.width - 1) / faceBox.width,
            cropScale
        )
        let newWidth: CGFloat = faceBox.width * scale
        let newHeight: CGFloat = faceBox.height * scale
        var left: CGFloat = faceBox.midX - newWidth / 2
        var bottom: CGFloat = faceBox.midY - newHeight / 2
        var right: CGFloat = faceBox.midX + newWidth / 2
        var top: CGFloat = faceBox.midY + newHeight / 2

        if left < 0 {
            right -= left
            left = 0
        }
        if bottom < 0 {
            top -= bottom
            bottom = 0
        }
        if right > imageSize.width - 1 {
            left -= right - imageSize.width + 1
            right = imageSize.width - 1
        }
        if top > imageSize.height - 1 {
            bottom -= top - imageSize.height + 1
            top = imageSize.height - 1
        }
        return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }
}
