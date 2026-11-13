import Foundation

/// โปรไฟล์ใบหน้าที่ได้จากการ enroll
///
/// `embeddings` เป็นข้อมูลชีวภาพ: ห้าม print / log / commit
/// เก็บได้เฉพาะใน `~/Library/Application Support/FaceUnlock/` สิทธิ์ 0600 (ผ่าน `FaceProfileStore.save`)
struct FaceProfile: Codable {
    let modelName: String
    let createdAt: Date
    let embeddings: [[Float]]

    /// ความคล้ายสูงสุดระหว่าง embedding สดกับ embedding ที่ enroll ไว้ทุกตัว
    /// ทุกตัวยาว 1 อยู่แล้ว ผลคูณจุด (dot product) จึงเท่ากับ cosine similarity
    /// คืน -1 ถ้าโปรไฟล์ไม่มี embedding เลย
    func highestSimilarity(to faceEmbedding: [Float]) -> Float {
        let similarities: [Float] = embeddings.map { enrolledEmbedding in
            zip(enrolledEmbedding, faceEmbedding)
                .reduce(0) { partialSum, valuePair in partialSum + valuePair.0 * valuePair.1 }
        }
        return similarities.max() ?? -1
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

    static func load() throws -> FaceProfile? {
        let fileURL: URL = try profileFileURL()
        if !FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) {
            return nil
        }
        let profileData: Data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(FaceProfile.self, from: profileData)
    }
}
