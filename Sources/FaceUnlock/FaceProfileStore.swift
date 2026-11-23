import Foundation

/// โปรไฟล์ใบหน้าที่ได้จากการ enroll
///
/// `embeddings` เป็นข้อมูลชีวภาพ: ห้าม print / log / commit
/// เก็บได้เฉพาะใน `~/Library/Application Support/FaceUnlock/` สิทธิ์ 0600 (ผ่าน `FaceProfileStore.save`)
struct FaceProfile: Codable {
    let modelName: String
    let createdAt: Date
    let embeddings: [[Float]]

    /// หน้าที่แอปเรียนรู้เพิ่มเองหลังปลดล็อกด้วยรหัส (แยกจากชุดที่ enroll เอง ลบทิ้งได้โดยไม่ต้อง enroll ใหม่)
    /// ไฟล์โปรไฟล์เก่าไม่มีคีย์นี้ → อ่านได้เป็นรายการว่าง
    var learnedEmbeddings: [[Float]] = []

    enum CodingKeys: String, CodingKey {
        case modelName, createdAt, embeddings, learnedEmbeddings
    }

    /// ความคล้ายสูงสุดระหว่าง embedding สดกับ embedding ที่ enroll ไว้และที่เรียนรู้เพิ่มทุกตัว
    /// ทุกตัวยาว 1 อยู่แล้ว ผลคูณจุด (dot product) จึงเท่ากับ cosine similarity
    /// คืน -1 ถ้าโปรไฟล์ไม่มี embedding เลย
    func highestSimilarity(to faceEmbedding: [Float]) -> Float {
        let similarities: [Float] = (embeddings + learnedEmbeddings).map { enrolledEmbedding in
            zip(enrolledEmbedding, faceEmbedding)
                .reduce(0) { partialSum, valuePair in partialSum + valuePair.0 * valuePair.1 }
        }
        return similarities.max() ?? -1
    }
}

extension FaceProfile {
    // ไว้ใน extension เพื่อให้ยังมี memberwise init (modelName:createdAt:embeddings:)
    init(from decoder: Decoder) throws {
        let container: KeyedDecodingContainer<CodingKeys> = try decoder.container(keyedBy: CodingKeys.self)
        modelName = try container.decode(String.self, forKey: .modelName)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        embeddings = try container.decode([[Float]].self, forKey: .embeddings)
        learnedEmbeddings = try container.decodeIfPresent([[Float]].self, forKey: .learnedEmbeddings) ?? []
    }

    /// เพิ่มหน้าที่เรียนรู้ ถ้าเกิน `maximumCount` ตัดตัวเก่าสุดทิ้ง (ชุดที่ enroll เองไม่ถูกแตะ)
    func addingLearnedEmbedding(_ learnedEmbedding: [Float], maximumCount: Int) -> FaceProfile {
        var updatedProfile: FaceProfile = self
        updatedProfile.learnedEmbeddings.append(learnedEmbedding)
        if updatedProfile.learnedEmbeddings.count > maximumCount {
            updatedProfile.learnedEmbeddings.removeFirst(updatedProfile.learnedEmbeddings.count - maximumCount)
        }
        return updatedProfile
    }
}

enum FaceProfileStore {
    static func profileFileURL() throws -> URL {
        let applicationSupportURLs: [URL] = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )
        guard let applicationSupportURL: URL = applicationSupportURLs.first else {
            throw FaceEmbeddingModelError.applicationSupportFolderNotFound
        }
        let appFolderURL: URL = applicationSupportURL.appending(path: "FaceUnlock")
        return appFolderURL.appending(path: "face-profile.json")
    }

    static func save(_ profile: FaceProfile) throws {
        let fileURL: URL = try profileFileURL()
        let appFolderURL: URL = fileURL.deletingLastPathComponent()

        // สร้างโฟลเดอร์ถ้ายังไม่มี
        try FileManager.default.createDirectory(at: appFolderURL, withIntermediateDirectories: true)

        let profileData: Data = try JSONEncoder().encode(profile)
        // .atomic: เขียนไฟล์ชั่วคราวก่อนแล้วสลับ ถ้าพังกลางทาง ไฟล์เดิมไม่เสีย
        try profileData.write(to: fileURL, options: .atomic)

        // ข้อมูลใบหน้าเป็นข้อมูลชีวภาพ: ไฟล์ 0600 (เจ้าของอ่าน/เขียนได้คนเดียว), โฟลเดอร์ 0700
        // ต้องเขียนเป็นเลขฐานแปด 0o... ถ้าเขียน 600 จะได้สิทธิ์ผิดโดยไม่มี error เตือน
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: fileURL.path(percentEncoded: false)
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: appFolderURL.path(percentEncoded: false)
        )
    }

    /// เก็บหน้าที่เรียนรู้เพิ่มลงโปรไฟล์ที่มีอยู่ (ไม่มีโปรไฟล์ = ไม่ทำอะไร) คืนจำนวนที่เรียนรู้ไว้ตอนนี้
    @discardableResult
    static func addLearnedEmbedding(_ learnedEmbedding: [Float], maximumCount: Int) throws -> Int? {
        guard let profile: FaceProfile = try load() else {
            return nil
        }
        let updatedProfile: FaceProfile = profile.addingLearnedEmbedding(
            learnedEmbedding, maximumCount: maximumCount)
        try save(updatedProfile)
        return updatedProfile.learnedEmbeddings.count
    }

    static func learnedEmbeddingCount() -> Int {
        return ((try? load()) ?? nil)?.learnedEmbeddings.count ?? 0
    }

    static func clearLearnedEmbeddings() throws {
        guard var profile: FaceProfile = try load() else {
            return
        }
        profile.learnedEmbeddings = []
        try save(profile)
    }

    static func load() throws -> FaceProfile? {
        let fileURL: URL = try profileFileURL()
        if !FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) {
            return nil
        }
        let profileData: Data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(FaceProfile.self, from: profileData)
    }
}
