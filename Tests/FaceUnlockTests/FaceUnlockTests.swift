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

@Test("the first samples set the neutral pose from their median")
func enrollmentCoverageNeutralPose() {
    var coverage: EnrollmentCoverage = EnrollmentCoverage()
    // กล้องอยู่เหนือจอ: มองตรงได้ pitch ~−17°
    for (yaw, pitch) in [(1.0, -17.0), (0.0, -16.0), (2.0, -18.0), (1.0, -17.0)] {
        coverage.record(embedding: [1, 0], yawDegrees: yaw, pitchDegrees: pitch)
    }
    #expect(coverage.frontalEmbeddings.count == coverage.frontalSampleCount)
    #expect(coverage.neutralYawDegrees == 1)
    #expect(coverage.neutralPitchDegrees == -17)
    #expect(coverage.coveredSectors.isEmpty)
}

@Test("a head turn is measured from the neutral pose, not from zero")
func enrollmentCoverageUsesNeutralPose() {
    var coverage: EnrollmentCoverage = EnrollmentCoverage()
    for _ in 1...coverage.frontalSampleCount {
        coverage.record(embedding: [1, 0], yawDegrees: 0, pitchDegrees: -17)
    }
    // pitch −17 คือท่าปกติ ไม่ใช่การก้ม
    // (#expect เรียกฟังก์ชัน mutating ข้างในไม่ได้ ต้องเก็บผลไว้ก่อน)
    let isNeutralRecorded: Bool = coverage.record(embedding: [0, 1], yawDegrees: 0, pitchDegrees: -17)
    #expect(!isNeutralRecorded)
    // เงยขึ้น 10° จากท่าปกติ → ทิศด้านบน (90°)
    let isUpRecorded: Bool = coverage.record(embedding: [0, 1], yawDegrees: 0, pitchDegrees: -7)
    #expect(isUpRecorded)
    #expect(coverage.coveredSectors == [3])
}

@Test("each direction keeps only its first embedding")
func enrollmentCoverageOnePerSector() {
    var coverage: EnrollmentCoverage = EnrollmentCoverage()
    for _ in 1...coverage.frontalSampleCount {
        coverage.record(embedding: [1, 0], yawDegrees: 0, pitchDegrees: 0)
    }
    let isFirstRecorded: Bool = coverage.record(embedding: [0, 1], yawDegrees: 20, pitchDegrees: 0)
    let isSecondRecorded: Bool = coverage.record(embedding: [0, 2], yawDegrees: 25, pitchDegrees: 0)
    #expect(isFirstRecorded)
    #expect(!isSecondRecorded)
    #expect(coverage.allEmbeddings.count == coverage.frontalSampleCount + 1)
}

@Test("enrollment is complete only when every direction is covered")
func enrollmentCoverageCompletesOnFullCircle() {
    var coverage: EnrollmentCoverage = EnrollmentCoverage()
    for _ in 1...coverage.frontalSampleCount {
        coverage.record(embedding: [1, 0], yawDegrees: 0, pitchDegrees: 0)
    }
    // หันเป็นวงกลม: ทิศละครั้ง กลางของแต่ละทิศ (15°, 45°, …) ไกลกว่าเกณฑ์ 2 เท่า
    for sector in 0..<coverage.sectorCount {
        #expect(!coverage.isComplete)
        let angleRadians: Double = (Double(sector) * 30 + 15) * .pi / 180
        coverage.record(
            embedding: [Float(sector), 1],
            yawDegrees: 2 * coverage.yawThresholdDegrees * cos(angleRadians),
            pitchDegrees: 2 * coverage.pitchThresholdDegrees * sin(angleRadians)
        )
    }
    #expect(coverage.isComplete)
    #expect(coverage.allEmbeddings.count == coverage.frontalSampleCount + coverage.sectorCount)
}

@Test("ring ticks map to every direction exactly once around the circle")
func enrollmentCoverageTicksCoverAllSectors() {
    let coverage: EnrollmentCoverage = EnrollmentCoverage()
    var ticksPerSector: [Int: Int] = [:]
    for tickIndex in 0..<60 {
        ticksPerSector[coverage.sector(forTickIndex: tickIndex, tickCount: 60), default: 0] += 1
    }
    #expect(ticksPerSector.count == coverage.sectorCount)
    #expect(ticksPerSector.values.allSatisfy { tickCount in tickCount == 5 })
    // ขีดบนสุดคือทิศเงย (มุม 90° อยู่ตรงรอยต่อของทิศ 2 กับ 3)
    let topTickSector: Int = coverage.sector(forTickIndex: 0, tickCount: 60)
    #expect(topTickSector == 2 || topTickSector == 3)
}

/// หน้าตรงครบ แล้วหันไปทุกทิศ ยกเว้น `skippedSectors`
func coverageMissing(_ skippedSectors: Set<Int>) -> EnrollmentCoverage {
    var coverage: EnrollmentCoverage = EnrollmentCoverage()
    for _ in 1...coverage.frontalSampleCount {
        coverage.record(embedding: [1, 0], yawDegrees: 0, pitchDegrees: 0)
    }
    for sector in 0..<coverage.sectorCount where !skippedSectors.contains(sector) {
        let angleRadians: Double = (Double(sector) * 30 + 15) * .pi / 180
        coverage.record(
            embedding: [Float(sector), 1],
            yawDegrees: 2 * coverage.yawThresholdDegrees * cos(angleRadians),
            pitchDegrees: 2 * coverage.pitchThresholdDegrees * sin(angleRadians)
        )
    }
    return coverage
}

@Test("the instruction asks to look straight until the neutral pose is known")
func enrollmentInstructionLookStraightFirst() {
    var coverage: EnrollmentCoverage = EnrollmentCoverage()
    #expect(coverage.instruction == EnrollmentCoverage.lookStraightInstruction)
    for _ in 1...coverage.frontalSampleCount {
        coverage.record(embedding: [1, 0], yawDegrees: 0, pitchDegrees: 0)
    }
    #expect(coverage.instruction == EnrollmentCoverage.circleInstruction)
}

@Test("the instruction names the direction when only the top is missing")
func enrollmentInstructionNamesMissingTop() {
    // ทิศ 2 กับ 3 คือ 60–120° รอบด้านบน (การกลับซ้ายขวาไม่เปลี่ยนด้านบน)
    let coverage: EnrollmentCoverage = coverageMissing([2, 3])
    #expect(coverage.instruction == "Tilt your head up")
}

@Test("the instruction follows the ring side, mirrored like the preview")
func enrollmentInstructionFollowsRingSide() {
    let fullCoverage: EnrollmentCoverage = coverageMissing([])
    // ทิศที่แสดงอยู่ฝั่งขวาของวง (มุมบนวงใกล้ 0°) ไม่ว่า mirrorsYaw จะเป็นค่าไหน
    let rightSideSectors: Set<Int> = Set(
        (0..<fullCoverage.sectorCount).filter { sector in
            let ringAngle: Double = fullCoverage.ringAngleDegrees(forSector: sector)
            return ringAngle < 30 || ringAngle > 330
        })
    #expect(rightSideSectors.count == 2)
    #expect(coverageMissing(rightSideSectors).instruction == "Turn your head to the right")
}

@Test("the instruction stays generic when many or opposite directions are missing")
func enrollmentInstructionGenericWhenSpread() {
    #expect(coverageMissing([0, 1, 2, 3, 4]).instruction == EnrollmentCoverage.circleInstruction)
    // ซ้ายกับขวาตรงข้ามกัน: ไม่มีทิศเดียวให้บอก
    #expect(coverageMissing([0, 6]).instruction == EnrollmentCoverage.circleInstruction)
}

// MARK: - หน้าที่เรียนรู้เพิ่ม (FaceProfile + AdaptiveLearning)

@Test("learned embeddings take part in the match like the enrolled ones")
func faceProfileMatchesLearnedEmbeddings() {
    var profile: FaceProfile = FaceProfile(modelName: "test", createdAt: Date(), embeddings: [[1, 0]])
    profile.learnedEmbeddings = [[0, 1]]
    #expect(profile.highestSimilarity(to: [0, 1]) == 1)
    #expect(profile.highestSimilarity(to: [1, 0]) == 1)
}

@Test("a profile saved before learning existed still decodes, with nothing learned")
func faceProfileDecodesOldFile() throws {
    let oldProfileJSON: String = """
        {"modelName":"test","createdAt":0,"embeddings":[[1,0]]}
        """
    let decodedProfile: FaceProfile = try JSONDecoder().decode(
        FaceProfile.self, from: Data(oldProfileJSON.utf8))
    #expect(decodedProfile.embeddings.count == 1)
    #expect(decodedProfile.learnedEmbeddings.isEmpty)
}

@Test("learned embeddings survive an encode and decode round trip")
func faceProfileLearnedRoundTrip() throws {
    var profile: FaceProfile = FaceProfile(modelName: "test", createdAt: Date(), embeddings: [[1, 0]])
    profile.learnedEmbeddings = [[0, 1]]
    let decodedProfile: FaceProfile = try JSONDecoder().decode(
        FaceProfile.self, from: try JSONEncoder().encode(profile))
    #expect(decodedProfile.learnedEmbeddings == [[0, 1]])
}

@Test("the oldest learned embedding is dropped beyond the maximum, enrolled ones are untouched")
func faceProfileTrimsLearnedEmbeddings() {
    var profile: FaceProfile = FaceProfile(modelName: "test", createdAt: Date(), embeddings: [[1, 0]])
    for index in 1...5 {
        profile = profile.addingLearnedEmbedding([Float(index), 0], maximumCount: 3)
    }
    #expect(profile.learnedEmbeddings == [[3, 0], [4, 0], [5, 0]])
    #expect(profile.embeddings == [[1, 0]])
}

/// สแกนเริ่มที่ `scanStart` แล้วเจอหน้าเกือบผ่าน 1 ตัวที่ +1 วินาที
func learningWithNearMiss(matchScore: Float = 0.78, isReal: Bool = true) -> (AdaptiveLearning, Date) {
    var learning: AdaptiveLearning = AdaptiveLearning()
    let scanStart: Date = Date(timeIntervalSince1970: 1_000)
    learning.startScan(now: scanStart)
    learning.consider(
        embedding: [1, 2],
        matchScore: matchScore,
        matchThreshold: 0.8,
        isAntiSpoofConfidentlyReal: isReal,
        now: scanStart.addingTimeInterval(1)
    )
    return (learning, scanStart)
}

@Test("a near miss followed by a password unlock is learned once")
func adaptiveLearningLearnsNearMiss() {
    var (learning, scanStart): (AdaptiveLearning, Date) = learningWithNearMiss()
    #expect(learning.embeddingToLearn(atUnlock: scanStart.addingTimeInterval(8)) == [1, 2])
    // ครั้งเดียว: ปลดล็อกครั้งถัดไปไม่เรียนรู้ซ้ำ
    #expect(learning.embeddingToLearn(atUnlock: scanStart.addingTimeInterval(9)) == nil)
}

@Test("scores that could be a stranger are not learned")
func adaptiveLearningRejectsLowScore() {
    // 0.72 สูงกว่าคนแปลกหน้าสูงสุดที่วัดได้ (0.717) นิดเดียวแต่ต่ำกว่าเกณฑ์เรียนรู้ 0.75
    var (learning, scanStart): (AdaptiveLearning, Date) = learningWithNearMiss(matchScore: 0.72)
    #expect(learning.embeddingToLearn(atUnlock: scanStart.addingTimeInterval(8)) == nil)
}

@Test("a face that already matches is not a near miss")
func adaptiveLearningIgnoresMatchedFace() {
    var (learning, scanStart): (AdaptiveLearning, Date) = learningWithNearMiss(matchScore: 0.85)
    #expect(learning.embeddingToLearn(atUnlock: scanStart.addingTimeInterval(8)) == nil)
}

@Test("a face that anti-spoofing is not sure about is not learned")
func adaptiveLearningNeedsRealFace() {
    var (learning, scanStart): (AdaptiveLearning, Date) = learningWithNearMiss(isReal: false)
    #expect(learning.embeddingToLearn(atUnlock: scanStart.addingTimeInterval(8)) == nil)
}

@Test("an unlock right after the scan started is the grace period, not a typed password")
func adaptiveLearningIgnoresQuickAutoUnlock() {
    var (learning, scanStart): (AdaptiveLearning, Date) = learningWithNearMiss()
    #expect(learning.embeddingToLearn(atUnlock: scanStart.addingTimeInterval(1.2)) == nil)
}

@Test("a candidate expires if the unlock comes much later")
func adaptiveLearningCandidateExpires() {
    var (learning, scanStart): (AdaptiveLearning, Date) = learningWithNearMiss()
    #expect(learning.embeddingToLearn(atUnlock: scanStart.addingTimeInterval(1 + 61)) == nil)
}

@Test("passing by face never learns from that scan")
func adaptiveLearningDiscardedOnPass() {
    var (learning, scanStart): (AdaptiveLearning, Date) = learningWithNearMiss()
    learning.discardCandidate()
    #expect(learning.embeddingToLearn(atUnlock: scanStart.addingTimeInterval(8)) == nil)
}

@Test("only the closest near miss of a scan is kept")
func adaptiveLearningKeepsBestCandidate() {
    var learning: AdaptiveLearning = AdaptiveLearning()
    let scanStart: Date = Date(timeIntervalSince1970: 1_000)
    learning.startScan(now: scanStart)
    for (embedding, score) in [([1, 0] as [Float], Float(0.76)), ([2, 0], 0.79), ([3, 0], 0.77)] {
        learning.consider(
            embedding: embedding, matchScore: score, matchThreshold: 0.8,
            isAntiSpoofConfidentlyReal: true, now: scanStart.addingTimeInterval(2))
    }
    #expect(learning.embeddingToLearn(atUnlock: scanStart.addingTimeInterval(8)) == [2, 0])
}

@Test("learning needs enough high anti-spoof scores, not just a few good frames")
func scanDecisionConfidentlyRealNeedsEnoughFrames() {
    var scanDecision: ScanDecision = ScanDecision()
    #expect(!scanDecision.isRecentAntiSpoofConfidentlyReal)
    for _ in 1..<scanDecision.antiSpoofVetoMinimumFrames {
        scanDecision.recordAntiSpoofScore(0.99)
    }
    #expect(!scanDecision.isRecentAntiSpoofConfidentlyReal)
    scanDecision.recordAntiSpoofScore(0.99)
    #expect(scanDecision.isRecentAntiSpoofConfidentlyReal)
    // ค่ากลางต่ำ (แบบ iPad ที่ได้ 0.19) ไม่ผ่าน
    var screenDecision: ScanDecision = ScanDecision()
    for _ in 1...screenDecision.antiSpoofVetoWindowSize {
        screenDecision.recordAntiSpoofScore(0.19)
    }
    #expect(!screenDecision.isRecentAntiSpoofConfidentlyReal)
}
