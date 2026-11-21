import Foundation
import Testing

@testable import FaceUnlock

@Test("highest similarity is 1 when the face equals an enrolled embedding")
func highestSimilarityMatchesExactEmbedding() {
    let profile: FaceProfile = FaceProfile(
        modelName: "test",
        createdAt: Date(),
        embeddings: [[1, 0], [0, 1]]
    )
    #expect(profile.highestSimilarity(to: [1, 0]) == 1)
}

@Test("highest similarity picks the closest enrolled embedding")
func highestSimilarityPicksClosestEmbedding() {
    let profile: FaceProfile = FaceProfile(
        modelName: "test",
        createdAt: Date(),
        embeddings: [[1, 0], [0, 1]]
    )
    // [0.6, 0.8]·[1, 0] = 0.6 และ [0.6, 0.8]·[0, 1] = 0.8 → ต้องได้ตัวที่มากกว่า
    let similarity: Float = profile.highestSimilarity(to: [0.6, 0.8])
    #expect(abs(similarity - 0.8) < 0.0001)
}

@Test("highest similarity is -1 for an empty profile")
func highestSimilarityOfEmptyProfile() {
    let profile: FaceProfile = FaceProfile(
        modelName: "test",
        createdAt: Date(),
        embeddings: []
    )
    #expect(profile.highestSimilarity(to: [1, 0]) == -1)
}

@Test("eye aspect ratio is height divided by width of the eye points")
func eyeAspectRatioDividesHeightByWidth() {
    let faceAnalyzer: FaceAnalyzer = FaceAnalyzer()
    // กว้าง 10 (x: 0 ถึง 10) สูง 3 (y: 0 ถึง 3) → 3 ÷ 10 = 0.3
    let eyePoints: [CGPoint] = [
        CGPoint(x: 0, y: 0),
        CGPoint(x: 10, y: 0),
        CGPoint(x: 5, y: 3),
    ]
    let eyeAspectRatio: Double = faceAnalyzer.eyeAspectRatio(eyePoints: eyePoints)
    #expect(abs(eyeAspectRatio - 0.3) < 0.0001)
}

@Test("eye aspect ratio is 0 when the eye has no width")
func eyeAspectRatioOfZeroWidthEye() {
    let faceAnalyzer: FaceAnalyzer = FaceAnalyzer()
    let eyePoints: [CGPoint] = [
        CGPoint(x: 5, y: 0),
        CGPoint(x: 5, y: 3),
    ]
    #expect(faceAnalyzer.eyeAspectRatio(eyePoints: eyePoints) == 0)
}

@Test("eye aspect ratio is 0 when there are no eye points")
func eyeAspectRatioWithoutPoints() {
    let faceAnalyzer: FaceAnalyzer = FaceAnalyzer()
    #expect(faceAnalyzer.eyeAspectRatio(eyePoints: []) == 0)
}

@Test("two matches in a row plus a blink while matched passes")
func scanDecisionPassesOnMatchesAndBlink() {
    var scanDecision: ScanDecision = ScanDecision()
    scanDecision.recordMatchScore(0.9)
    scanDecision.recordMatchScore(0.9)
    scanDecision.recordBlink()
    #expect(scanDecision.isPassed)
}

@Test("a single match plus a blink does not pass")
func scanDecisionNeedsConsecutiveMatches() {
    var scanDecision: ScanDecision = ScanDecision()
    scanDecision.recordMatchScore(0.9)
    scanDecision.recordBlink()
    #expect(!scanDecision.isPassed)
}

@Test("a blink before the face matches does not count")
func scanDecisionIgnoresBlinkBeforeMatch() {
    var scanDecision: ScanDecision = ScanDecision()
    // กันการถือรูปเจ้าของให้หน้าตรง แล้วสลับเป็นหน้าคนอื่นมากะพริบ
    scanDecision.recordMatchScore(0.3)
    scanDecision.recordBlink()
    scanDecision.recordMatchScore(0.9)
    scanDecision.recordMatchScore(0.9)
    #expect(!scanDecision.isPassed)
}

@Test("a failed score in between resets the consecutive matches")
func scanDecisionResetsOnFailedScore() {
    var scanDecision: ScanDecision = ScanDecision()
    scanDecision.recordMatchScore(0.9)
    scanDecision.recordMatchScore(0.3)
    scanDecision.recordMatchScore(0.9)
    #expect(scanDecision.consecutiveMatchCount == 1)
    scanDecision.recordBlink()
    #expect(!scanDecision.isPassed)
}

@Test("a photo that never blinks never passes")
func scanDecisionRejectsPhotoWithoutBlink() {
    var scanDecision: ScanDecision = ScanDecision()
    // รูปบนมือถือได้คะแนน 0.88–0.94 ทุกเฟรม แต่กะพริบไม่ได้
    for _ in 1...10 {
        scanDecision.recordMatchScore(0.9)
    }
    #expect(!scanDecision.isPassed)
}

@Test("a real face on consecutive anti-spoof frames passes without a blink")
func scanDecisionPassesOnAntiSpoofWithoutBlink() {
    var scanDecision: ScanDecision = ScanDecision()
    scanDecision.recordMatchScore(0.9)
    scanDecision.recordMatchScore(0.9)
    for _ in 1...scanDecision.requiredConsecutiveRealFrames {
        scanDecision.recordAntiSpoofScore(0.995)
    }
    #expect(scanDecision.isPassed)
}

@Test("anti-spoof frames before the face matches do not count")
func scanDecisionIgnoresAntiSpoofBeforeMatch() {
    var scanDecision: ScanDecision = ScanDecision()
    // หน้าจริงของคนอื่นผ่าน anti-spoof ได้ แต่ต้องเป็นหน้าเดียวกับที่ match
    for _ in 1...scanDecision.requiredConsecutiveRealFrames {
        scanDecision.recordAntiSpoofScore(0.995)
    }
    scanDecision.recordMatchScore(0.9)
    scanDecision.recordMatchScore(0.9)
    #expect(!scanDecision.isPassed)
}

@Test("one low anti-spoof frame restarts the count")
func scanDecisionResetsAntiSpoofRun() {
    var scanDecision: ScanDecision = ScanDecision()
    scanDecision.recordMatchScore(0.9)
    scanDecision.recordMatchScore(0.9)
    let almostEnoughFrames: Int = scanDecision.requiredConsecutiveRealFrames - 1
    for _ in 1...almostEnoughFrames {
        scanDecision.recordAntiSpoofScore(0.995)
    }
    scanDecision.recordAntiSpoofScore(0.5)
    #expect(scanDecision.consecutiveRealFrameCount == 0)
    for _ in 1...almostEnoughFrames {
        scanDecision.recordAntiSpoofScore(0.995)
    }
    #expect(!scanDecision.isPassed)
}

@Test("a matched face on a screen never passes anti-spoof")
func scanDecisionRejectsScreenSpoof() {
    var scanDecision: ScanDecision = ScanDecision()
    // iPad ใกล้ สว่าง ห้องมืด: สูงสุด 0.616 ในทุกเฟรมที่วัด (คะแนน match สูงเหมือนหน้าจริง)
    scanDecision.recordMatchScore(0.9)
    scanDecision.recordMatchScore(0.9)
    for _ in 1...100 {
        scanDecision.recordAntiSpoofScore(0.616)
    }
    #expect(!scanDecision.isPassed)
}

@Test("anti-spoof crop grows the face box around its center")
func antiSpoofCropGrowsAroundCenter() {
    // หน้าอยู่กลางภาพ ขยาย ×2 แล้วยังอยู่ในภาพ: จุดกลางเดิม ขนาด ×2
    let cropRect: CGRect = AntiSpoofModel.cropRect(
        faceBox: CGRect(x: 400, y: 300, width: 100, height: 100),
        imageSize: CGSize(width: 1000, height: 1000),
        cropScale: 2
    )
    #expect(abs(cropRect.midX - 450) < 0.0001)
    #expect(abs(cropRect.midY - 350) < 0.0001)
    #expect(abs(cropRect.width - 200) < 0.0001)
    #expect(abs(cropRect.height - 200) < 0.0001)
}

@Test("anti-spoof crop is shifted inside the image instead of padded")
func antiSpoofCropShiftsInside() {
    // หน้าชิดซ้ายล่าง: กรอบที่ขยายแล้วล้นขอบ ต้องเลื่อนเข้ามา ขนาดเท่าเดิม
    let cropRect: CGRect = AntiSpoofModel.cropRect(
        faceBox: CGRect(x: 0, y: 0, width: 100, height: 100),
        imageSize: CGSize(width: 1000, height: 1000),
        cropScale: 4
    )
    #expect(cropRect.minX == 0)
    #expect(cropRect.minY == 0)
    #expect(abs(cropRect.width - 400) < 0.0001)
    #expect(abs(cropRect.height - 400) < 0.0001)
}

@Test("anti-spoof crop scale is limited by the image size")
func antiSpoofCropLimitedByImage() {
    // ×4 ของหน้าสูง 500 ใหญ่กว่าภาพสูง 1000: scale ถูกลดเหลือ (1000 − 1) / 500
    let cropRect: CGRect = AntiSpoofModel.cropRect(
        faceBox: CGRect(x: 600, y: 250, width: 400, height: 500),
        imageSize: CGSize(width: 2000, height: 1000),
        cropScale: 4
    )
    #expect(abs(cropRect.height - 999) < 0.0001)
    #expect(cropRect.minY >= 0)
    #expect(cropRect.maxY <= 999.0001)
}

@Test("a blink is vetoed when recent anti-spoof scores are clearly fake")
func scanDecisionVetoesBlinkOnFakeScores() {
    var scanDecision: ScanDecision = ScanDecision()
    // วิดีโอเจ้าของที่กะพริบบนจอ: หน้าตรง กะพริบได้ แต่ anti-spoof ≤ 0.05 ทุกเฟรม
    scanDecision.recordMatchScore(0.9)
    scanDecision.recordMatchScore(0.9)
    for _ in 1...scanDecision.antiSpoofVetoWindowSize {
        scanDecision.recordAntiSpoofScore(0.05)
    }
    scanDecision.recordBlink()
    #expect(!scanDecision.isPassed)
}

@Test("a blink still passes when anti-spoof is real but below the anti-spoof pass threshold")
func scanDecisionKeepsBlinkOnRealScores() {
    var scanDecision: ScanDecision = ScanDecision()
    // หน้าจริงย้อนแสง: anti-spoof ไม่ถึง 0.99 ติดกัน แต่ค่ากลาง ~0.9 → กะพริบยังใช้ได้
    scanDecision.recordMatchScore(0.9)
    scanDecision.recordMatchScore(0.9)
    for _ in 1...scanDecision.antiSpoofVetoWindowSize {
        scanDecision.recordAntiSpoofScore(0.9)
    }
    scanDecision.recordBlink()
    #expect(scanDecision.isPassed)
}

@Test("a few very low frames among real ones do not veto the blink")
func scanDecisionUsesMedianForVeto() {
    var scanDecision: ScanDecision = ScanDecision()
    // หน้าจริงย้อนแสงมีบางเฟรมตกถึง 0.03: ใช้ค่ากลาง ไม่ใช่ค่าต่ำสุด
    scanDecision.recordMatchScore(0.9)
    scanDecision.recordMatchScore(0.9)
    for frameIndex in 1...scanDecision.antiSpoofVetoWindowSize {
        scanDecision.recordAntiSpoofScore(frameIndex % 3 == 0 ? 0.03 : 0.95)
    }
    #expect(!scanDecision.isRecentAntiSpoofClearlyFake)
    scanDecision.recordBlink()
    #expect(scanDecision.isPassed)
}

@Test("only the most recent anti-spoof scores count for the veto")
func scanDecisionVetoWindowForgetsOldScores() {
    var scanDecision: ScanDecision = ScanDecision()
    for _ in 1...scanDecision.antiSpoofVetoWindowSize {
        scanDecision.recordAntiSpoofScore(0.05)
    }
    #expect(scanDecision.isRecentAntiSpoofClearlyFake)
    for _ in 1...scanDecision.antiSpoofVetoWindowSize {
        scanDecision.recordAntiSpoofScore(0.95)
    }
    #expect(!scanDecision.isRecentAntiSpoofClearlyFake)
    #expect(scanDecision.recentAntiSpoofScores.count == scanDecision.antiSpoofVetoWindowSize)
}
