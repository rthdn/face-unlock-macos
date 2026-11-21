import Foundation

/// กติกา enroll แบบ iPhone: หันหัวให้ครบทุกทิศรอบวง แล้วเก็บ embedding จากแต่ละทิศ
///
/// รู้แค่ embedding กับมุมหัว (yaw / pitch เป็นองศา) ไม่รู้จักกล้องหรือ UI จึงทดสอบแยกได้
///
/// วัดจากวิดีโอหันหัวเป็นวงกลมบนกล้อง Mac (2026-11-21):
/// - ท่าปกติไม่ใช่ 0°: กล้องอยู่เหนือจอ มองจอตรงๆ ได้ pitch ~−17° → คิดมุมเทียบท่าปกติของแต่ละคน
/// - ซ้ายขวาหันได้กว้าง (−67° … +45°) แต่เงยได้แค่ ~10° จากท่าปกติ (ก้มได้ ~22°)
/// - เกณฑ์ 12° / 6° ครอบคลุม 10/12 ทิศในวิดีโอนั้น (ขาดแค่ด้านบนที่แทบไม่ได้เงย)
struct EnrollmentCoverage {
    let sectorCount: Int = 12

    // ต้องหันออกจากท่าปกติอย่างน้อยเท่านี้ถึงนับเป็นทิศหนึ่ง (เกณฑ์เป็นวงรี: ก้มเงยทำได้แคบกว่า)
    let yawThresholdDegrees: Double = 12
    let pitchThresholdDegrees: Double = 6

    // ตัวอย่างแรกๆ ตอนมองตรง: ใช้หาท่าปกติ และเก็บเป็น embedding หน้าตรง
    let frontalSampleCount: Int = 4

    private(set) var frontalEmbeddings: [[Float]] = []
    private(set) var frontalYawValues: [Double] = []
    private(set) var frontalPitchValues: [Double] = []
    private(set) var sectorEmbeddings: [Int: [Float]] = [:]

    var neutralYawDegrees: Double? {
        return Self.median(frontalYawValues)
    }

    var neutralPitchDegrees: Double? {
        return Self.median(frontalPitchValues)
    }

    var coveredSectors: Set<Int> {
        return Set(sectorEmbeddings.keys)
    }

    var isComplete: Bool {
        return frontalEmbeddings.count >= frontalSampleCount && sectorEmbeddings.count == sectorCount
    }

    /// หน้าตรงก่อน ตามด้วยทิศ 0 ถึง 11
    var allEmbeddings: [[Float]] {
        let sortedSectors: [Int] = sectorEmbeddings.keys.sorted()
        return frontalEmbeddings + sortedSectors.compactMap { sector in sectorEmbeddings[sector] }
    }

    /// คืน true ถ้าเก็บตัวอย่างนี้ (หน้าตรงตอนเริ่ม หรือทิศที่ยังไม่มี)
    @discardableResult
    mutating func record(embedding: [Float], yawDegrees: Double, pitchDegrees: Double) -> Bool {
        if frontalEmbeddings.count < frontalSampleCount {
            frontalEmbeddings.append(embedding)
            frontalYawValues.append(yawDegrees)
            frontalPitchValues.append(pitchDegrees)
            return true
        }
        guard let neutralYaw: Double = neutralYawDegrees,
            let neutralPitch: Double = neutralPitchDegrees,
            let sector: Int = sector(
                relativeYawDegrees: yawDegrees - neutralYaw,
                relativePitchDegrees: pitchDegrees - neutralPitch
            ),
            sectorEmbeddings[sector] == nil
        else {
            return false
        }
        sectorEmbeddings[sector] = embedding
        return true
    }

    /// ทิศของหัวเทียบท่าปกติ: 0 = yaw บวก (x บวก), ทวนเข็มนาฬิกา, 90° = เงย (pitch บวก)
    /// nil ถ้ายังอยู่ใกล้ท่าปกติ (ในวงรีของเกณฑ์)
    func sector(relativeYawDegrees: Double, relativePitchDegrees: Double) -> Int? {
        let normalizedX: Double = relativeYawDegrees / yawThresholdDegrees
        let normalizedY: Double = relativePitchDegrees / pitchThresholdDegrees
        guard (normalizedX * normalizedX + normalizedY * normalizedY) >= 1 else {
            return nil
        }
        var angleDegrees: Double = atan2(normalizedY, normalizedX) * 180 / .pi
        if angleDegrees < 0 {
            angleDegrees += 360
        }
        let sectorWidthDegrees: Double = 360 / Double(sectorCount)
        return min(Int(angleDegrees / sectorWidthDegrees), sectorCount - 1)
    }

    /// ทิศของขีดบนวงแหวน (ขีด 0 อยู่บนสุด เรียงตามเข็มนาฬิกา) ให้ตรงกับ `sector(...)`
    ///
    /// ภาพกล้องในหน้าต่างสะท้อนแบบกระจก: `mirrorsYaw` กลับซ้ายขวาให้หันขวาแล้วขีดฝั่งขวาเขียว
    /// (ถ้าลองแล้วกลับด้าน ให้สลับค่านี้)
    static let mirrorsYaw: Bool = true

    func sector(forTickIndex tickIndex: Int, tickCount: Int) -> Int {
        // ขีดอยู่ที่มุม (ตามเข็มจากบนสุด) → มุมแบบคณิตศาสตร์ (ทวนเข็มจากขวา)
        let clockwiseFromTopDegrees: Double = Double(tickIndex) / Double(tickCount) * 360
        var angleDegrees: Double = 90 - clockwiseFromTopDegrees
        if Self.mirrorsYaw {
            angleDegrees = 180 - angleDegrees
        }
        angleDegrees = angleDegrees.truncatingRemainder(dividingBy: 360)
        if angleDegrees < 0 {
            angleDegrees += 360
        }
        let sectorWidthDegrees: Double = 360 / Double(sectorCount)
        return min(Int(angleDegrees / sectorWidthDegrees), sectorCount - 1)
    }

    /// มุมกลางของทิศเมื่อแสดงบนวงแหวน (แบบคณิตศาสตร์: 0 = ขวาของวง, 90 = บน) หลังกลับซ้ายขวาตามภาพกระจก
    /// ใช้ตั้งชื่อทิศในข้อความ ให้ตรงกับขีดที่ผู้ใช้เห็นบนวงเสมอ
    func ringAngleDegrees(forSector sector: Int) -> Double {
        let sectorWidthDegrees: Double = 360 / Double(sectorCount)
        var angleDegrees: Double = (Double(sector) + 0.5) * sectorWidthDegrees
        if Self.mirrorsYaw {
            angleDegrees = 180 - angleDegrees
        }
        angleDegrees = angleDegrees.truncatingRemainder(dividingBy: 360)
        return angleDegrees < 0 ? angleDegrees + 360 : angleDegrees
    }

    static let lookStraightInstruction: String = "Look straight at the camera"
    static let circleInstruction: String = "Move your head slowly to complete the circle"

    // เหลือไม่เกินเท่านี้ค่อยบอกทิศ (เหลือเยอะ = วงขีดบอกเองได้ชัดกว่า)
    let maximumMissingSectorsForHint: Int = 3

    /// ข้อความระหว่าง enroll: มองตรงก่อน → หันเป็นวง → ใกล้ครบแล้วบอกทิศที่ขาด
    var instruction: String {
        if frontalEmbeddings.count < frontalSampleCount {
            return Self.lookStraightInstruction
        }
        let missingSectors: [Int] = (0..<sectorCount).filter { sector in sectorEmbeddings[sector] == nil }
        guard !missingSectors.isEmpty, missingSectors.count <= maximumMissingSectorsForHint else {
            return Self.circleInstruction
        }
        // ทิศเฉลี่ยของทิศที่ขาด (เฉลี่ยเป็นเวกเตอร์ เพราะมุม 350° กับ 10° อยู่ติดกัน)
        var sumX: Double = 0
        var sumY: Double = 0
        for sector in missingSectors {
            let angleRadians: Double = ringAngleDegrees(forSector: sector) * .pi / 180
            sumX += cos(angleRadians)
            sumY += sin(angleRadians)
        }
        // ขาดสองฝั่งตรงข้ามกัน: ไม่มีทิศเดียวให้บอก
        guard (sumX * sumX + sumY * sumY).squareRoot() > 0.5 else {
            return Self.circleInstruction
        }
        var meanAngleDegrees: Double = atan2(sumY, sumX) * 180 / .pi
        if meanAngleDegrees < 0 {
            meanAngleDegrees += 360
        }
        return Self.directionInstruction(ringAngleDegrees: meanAngleDegrees)
    }

    /// ชื่อทิศ 8 ทิศตามตำแหน่งบนวง (ภาพกระจก: ขวาของวง = ขวาของผู้ใช้)
    static func directionInstruction(ringAngleDegrees: Double) -> String {
        let directionIndex: Int = Int(((ringAngleDegrees + 22.5) / 45).rounded(.down)) % 8
        let instructions: [String] = [
            "Turn your head to the right",
            "Tilt your head up and to the right",
            "Tilt your head up",
            "Tilt your head up and to the left",
            "Turn your head to the left",
            "Tilt your head down and to the left",
            "Tilt your head down",
            "Tilt your head down and to the right",
        ]
        return instructions[directionIndex]
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else {
            return nil
        }
        let sortedValues: [Double] = values.sorted()
        return sortedValues[sortedValues.count / 2]
    }
}
