import Foundation

/// กติกาเรียนรู้หน้าเพิ่มเองแบบ Face ID: สแกน "เกือบผ่าน" แล้วเจ้าของปลดล็อกด้วยรหัส/Touch ID เอง
/// → หน้าที่กล้องเห็นตอนนั้นคือเจ้าของ เก็บเพิ่มไว้ ครั้งหน้าแสงแบบนั้นจะผ่านเอง ไม่ต้อง enroll ใหม่
///
/// รู้แค่คะแนน เวลา และ embedding ไม่รู้จักกล้อง Keychain หรือไฟล์ จึงทดสอบแยกได้
/// กติกาทั้งหมดมีไว้กันไม่ให้โปรไฟล์ค่อยๆ เอียงไปหาคนอื่น:
/// - เรียนรู้เฉพาะหลังปลดล็อกด้วยรหัส (ไม่เรียนรู้จากที่หน้าผ่านเอง: ถ้าคนอื่นหลุดผ่านได้ครั้งหนึ่ง โปรไฟล์จะไม่ตามเขาไป)
/// - ต้องเป็นหน้าที่ anti-spoof มั่นใจว่าจริง (ไม่เรียนรู้จากรูป/จอ)
/// - ต้องได้คะแนนสูงกว่าคนแปลกหน้าทุกคนที่วัดไว้
/// - เก็บได้สูงสุดครั้งละ 1 ตัวต่อการสแกนหนึ่งรอบ (ตัวที่ใกล้ที่สุด) และตัวเก่าสุดถูกแทนเมื่อเกินจำนวนสูงสุด
struct AdaptiveLearning {
    struct Candidate {
        let embedding: [Float]
        let matchScore: Float
    }

    // คนแปลกหน้า 5,749 คนจาก LFW ได้สูงสุด 0.717 กับโปรไฟล์จริง (script/measure_impostors.py)
    // ต่ำกว่านี้ถึงจะ "เกือบผ่าน" ก็อาจเป็นคนอื่น → ไม่เก็บ
    let minimumMatchScore: Float = 0.75

    let maximumLearnedCount: Int = 10

    // รหัสพิมพ์ช้า: คนที่สแกนแล้วต้องพิมพ์รหัส อาจใช้เวลานานหลังสแกนจบ (สแกนจบที่ 10 วินาที)
    let candidateLifetimeSeconds: Double = 60

    // ปลดล็อกเร็วเกินไปหลังเริ่มสแกน = ไม่ใช่พิมพ์รหัส แต่เป็นปลดล็อกเองในช่วงผ่อนผัน ("Require password after
    // sleep" มีหน่วงเวลา: จอปลดเองภายใน ~1 วินาทีหลังปลุก) ซึ่งไม่ได้พิสูจน์ว่าเป็นเจ้าของ
    let minimumSecondsFromScanStartToUnlock: Double = 2

    private(set) var scanStartDate: Date?

    private(set) var candidate: Candidate?

    private(set) var candidateDate: Date?

    mutating func startScan(now: Date) {
        scanStartDate = now
        candidate = nil
        candidateDate = nil
    }

    /// เรียกทุกครั้งที่มีคะแนน match ตอนสแกน: เก็บไว้เฉพาะตัวที่ "เกือบผ่าน" และดีที่สุดของรอบนี้
    mutating func consider(
        embedding: [Float],
        matchScore: Float,
        matchThreshold: Float,
        isAntiSpoofConfidentlyReal: Bool,
        now: Date
    ) {
        guard matchScore >= minimumMatchScore,
            matchScore < matchThreshold,
            isAntiSpoofConfidentlyReal
        else {
            return
        }
        if let currentCandidate: Candidate = candidate, currentCandidate.matchScore >= matchScore {
            return
        }
        candidate = Candidate(embedding: embedding, matchScore: matchScore)
        candidateDate = now
    }

    /// หน้าผ่านเอง (PASS): ห้ามเรียนรู้จากรอบนี้
    mutating func discardCandidate() {
        candidate = nil
        candidateDate = nil
    }

    /// เรียกเมื่อเครื่องปลดล็อกโดยไม่ใช่เพราะหน้าผ่าน: คืน embedding ที่ควรเก็บ (ครั้งเดียว) หรือ nil
    mutating func embeddingToLearn(atUnlock now: Date) -> [Float]? {
        defer {
            discardCandidate()
        }
        guard let candidate: Candidate = candidate,
            let candidateDate: Date = candidateDate,
            let scanStartDate: Date = scanStartDate,
            now.timeIntervalSince(candidateDate) <= candidateLifetimeSeconds,
            now.timeIntervalSince(scanStartDate) >= minimumSecondsFromScanStartToUnlock
        else {
            return nil
        }
        return candidate.embedding
    }
}
