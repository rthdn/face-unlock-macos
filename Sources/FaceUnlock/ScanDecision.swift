/// กติกาตัดสินว่าการสแกนหนึ่งรอบ "ผ่าน" หรือยัง
///
/// รู้แค่คะแนนความคล้ายและการกะพริบ ไม่รู้จักกล้อง หน้าจอ หรือ Keychain จึงทดสอบแยกได้
/// เริ่มสแกนใหม่ให้สร้างค่าใหม่ (`ScanDecision()`) แทนการล้างทีละ property
struct ScanDecision {
    // เกณฑ์ตั้งต้น: หน้าเจ้าของผ่านกล้อง Mac ได้ ~0.75–0.98, คนอื่นจากรูปมือถือได้ ≤ ~0.31
    // ตั้งเอียงไปทางสูง เพราะยอมรับคนผิด = ปลดล็อกเครื่องให้คนอื่น ส่วนปฏิเสธเจ้าของ = แค่พิมพ์รหัสเอง
    let matchScoreThreshold: Float = 0.7

    // ต้องผ่านเกณฑ์ติดกัน กันค่าที่พุ่งขึ้นครั้งเดียวจากเฟรมแปลกๆ
    let requiredConsecutiveMatches: Int = 2

    private(set) var consecutiveMatchCount: Int = 0

    // นับกะพริบเฉพาะตอนที่คะแนนล่าสุดผ่านเกณฑ์ (หน้าที่กะพริบต้องเป็นหน้าที่ตรง)
    // การกะพริบคือด่านเดียวที่กันรูปถ่าย
    private(set) var isLatestEmbeddingMatched: Bool = false

    private(set) var hasMatchedDuringScan: Bool = false

    private(set) var hasBlinkedWhileMatched: Bool = false

    var isPassed: Bool {
        return hasMatchedDuringScan && hasBlinkedWhileMatched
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
        }
    }

    mutating func recordBlink() {
        if isLatestEmbeddingMatched {
            hasBlinkedWhileMatched = true
        }
    }
}
