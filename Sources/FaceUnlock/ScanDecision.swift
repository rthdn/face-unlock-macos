/// กติกาตัดสินว่าการสแกนหนึ่งรอบ "ผ่าน" หรือยัง
///
/// ผ่าน = หน้าตรง (match ติดกัน) และผ่านด่าน liveness อย่างใดอย่างหนึ่ง ระหว่างที่หน้ายัง match อยู่:
/// กะพริบตา หรือ anti-spoofing (Minivision) ได้คะแนนหน้าจริงสูงติดกันหลายเฟรม
/// การกะพริบไม่นับ ถ้า anti-spoof ช่วงล่าสุดบอกชัดว่าเป็นของปลอม (กันวิดีโอเจ้าของที่กะพริบบนจอ)
///
/// รู้แค่คะแนนความคล้าย การกะพริบ และคะแนน anti-spoof ไม่รู้จักกล้อง หน้าจอ หรือ Keychain จึงทดสอบแยกได้
/// เริ่มสแกนใหม่ให้สร้างค่าใหม่ (`ScanDecision()`) แทนการล้างทีละ property
struct ScanDecision {
    // หน้าเจ้าของบนหน้าจอล็อกได้ ~0.85–0.98 (หันเอียงตกถึง ~0.6–0.75)
    // คนแปลกหน้า 5,749 คนจาก LFW เทียบกับโปรไฟล์ที่ enroll จากกล้อง Mac (script/measure_impostors.py):
    // สูงสุด 0.729 — ที่เกณฑ์เดิม 0.7 มีคนผ่านได้ 1 คน จึงขยับเป็น 0.8 (ห่างจากคนอื่นสูงสุด ~0.07)
    // เอียงไปทางสูง เพราะยอมรับคนผิด = ปลดล็อกเครื่องให้คนอื่น ส่วนปฏิเสธเจ้าของ = แค่พิมพ์รหัสเอง
    let matchScoreThreshold: Float = 0.8

    // anti-spoof (ความน่าจะเป็นว่าเป็นหน้าจริง) วัดทุกเฟรมจากวิดีโอกล้อง Mac:
    // ของปลอม (รูป/วิดีโอบน iPad ใกล้ สว่าง ห้องมืด, รูปบนมือถือ) ไม่เคยถึง 0.99 สักเฟรม (สูงสุด 0.616)
    // หน้าจริงเกือบทุกเฟรมเกิน 0.99 (ย้อนแสงเหลือ 38–44% ของเฟรม)
    let antiSpoofThreshold: Float = 0.99

    // ต้องเกินเกณฑ์ติดกัน: หน้าจริงย้อนแสงยังผ่านติดกันได้ 52 เฟรม
    // ค่านี้ขึ้นกับว่าแอปรันโมเดลถี่แค่ไหน (10 ครั้ง ≈ 0.5 วิ ถ้ารันทุกเฟรมที่ ~20 fps)
    let requiredConsecutiveRealFrames: Int = 10

    // veto การกะพริบ: ค่ากลางของคะแนน anti-spoof ล่าสุดต่ำกว่านี้ = ของปลอมชัดเจน ไม่นับการกะพริบ
    // ค่ากลางที่วัดได้: หน้าจริงในแอป 0.990–1.000, หน้าจริงย้อนแสง (Python, แย่สุด) 0.90,
    // iPad รูปนิ่งในแอป 0.19, iPad วิดีโอ (Python) ≤ 0.005 → 0.5 ห่างจากทั้งสองฝั่ง
    let antiSpoofVetoMedian: Float = 0.5

    // ใช้ค่ากลางของหลายเฟรม ไม่ใช่เฟรมเดียว: หน้าจริงย้อนแสงมีบางเฟรมตกถึง 0.03
    let antiSpoofVetoWindowSize: Int = 15

    // มีคะแนนน้อยกว่านี้ = ยังไม่มีหลักฐานพอ (หรือไม่มีโมเดล anti-spoof) → ไม่ veto การกะพริบทำงานเหมือนเดิม
    let antiSpoofVetoMinimumFrames: Int = 5

    // ต้องผ่านเกณฑ์ติดกัน กันค่าที่พุ่งขึ้นครั้งเดียวจากเฟรมแปลกๆ
    let requiredConsecutiveMatches: Int = 2

    private(set) var consecutiveMatchCount: Int = 0

    // นับกะพริบเฉพาะตอนที่คะแนนล่าสุดผ่านเกณฑ์ (หน้าที่กะพริบต้องเป็นหน้าที่ตรง)
    // การกะพริบคือด่านเดียวที่กันรูปถ่าย
    private(set) var isLatestEmbeddingMatched: Bool = false

    private(set) var hasMatchedDuringScan: Bool = false

    private(set) var hasBlinkedWhileMatched: Bool = false

    private(set) var consecutiveRealFrameCount: Int = 0

    private(set) var hasPassedAntiSpoofWhileMatched: Bool = false

    // คะแนน anti-spoof ล่าสุด (ไม่เกิน antiSpoofVetoWindowSize ตัว) ทุกเฟรมที่เจอหน้า ไม่ว่าจะ match หรือไม่
    private(set) var recentAntiSpoofScores: [Float] = []

    /// anti-spoof ช่วงล่าสุดบอกชัดว่าเป็นของปลอม
    var isRecentAntiSpoofClearlyFake: Bool {
        guard let medianScore: Float = recentAntiSpoofMedian else {
            return false
        }
        return medianScore < antiSpoofVetoMedian
    }

    // เรียนรู้หน้าเพิ่ม (AdaptiveLearning) ต้องมั่นใจว่าเป็นหน้าจริง: ค่ากลางสูง และต้องมีคะแนนพอ
    // ไม่มีโมเดล anti-spoof = ไม่มีคะแนน = ไม่เรียนรู้ (ต่างจาก veto ที่ถือว่าไม่รู้ = ไม่ห้าม)
    // หน้าจริงในแอปได้ค่ากลาง 0.990–1.000, ย้อนแสงแย่สุด (Python) 0.90
    let antiSpoofLearningMedian: Float = 0.9

    var isRecentAntiSpoofConfidentlyReal: Bool {
        guard let medianScore: Float = recentAntiSpoofMedian else {
            return false
        }
        return medianScore >= antiSpoofLearningMedian
    }

    private var recentAntiSpoofMedian: Float? {
        guard recentAntiSpoofScores.count >= antiSpoofVetoMinimumFrames else {
            return nil
        }
        let sortedScores: [Float] = recentAntiSpoofScores.sorted()
        return sortedScores[sortedScores.count / 2]
    }

    var isPassed: Bool {
        return hasMatchedDuringScan && (hasBlinkedWhileMatched || hasPassedAntiSpoofWhileMatched)
    }

    mutating func recordMatchScore(_ matchScore: Float) {
        if matchScore >= matchScoreThreshold {
            consecutiveMatchCount += 1
            isLatestEmbeddingMatched = true
            if consecutiveMatchCount >= requiredConsecutiveMatches {
                hasMatchedDuringScan = true
            }
        } else {
            consecutiveMatchCount = 0
            isLatestEmbeddingMatched = false
            // หน้าหลุด match: การนับ anti-spoof ต้องเริ่มใหม่
            consecutiveRealFrameCount = 0
        }
    }

    mutating func recordBlink() {
        if isLatestEmbeddingMatched && !isRecentAntiSpoofClearlyFake {
            hasBlinkedWhileMatched = true
        }
    }

    /// นับเฉพาะตอนหน้าล่าสุด match (หน้าที่ผ่านด่านนี้ต้องเป็นหน้าเดียวกับที่ match) และต้องติดกัน
    mutating func recordAntiSpoofScore(_ realProbability: Float) {
        recentAntiSpoofScores.append(realProbability)
        if recentAntiSpoofScores.count > antiSpoofVetoWindowSize {
            recentAntiSpoofScores.removeFirst()
        }
        if isLatestEmbeddingMatched && realProbability > antiSpoofThreshold {
            consecutiveRealFrameCount += 1
            if consecutiveRealFrameCount >= requiredConsecutiveRealFrames {
                hasPassedAntiSpoofWhileMatched = true
            }
        } else {
            consecutiveRealFrameCount = 0
        }
    }
}
