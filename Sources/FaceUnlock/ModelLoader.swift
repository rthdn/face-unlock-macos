import CoreML
import Vision

enum FaceEmbeddingModelError: Error {
    case applicationSupportFolderNotFound
}

/// โหลดโมเดล Core ML จาก `~/Library/Application Support/FaceUnlock/<name>.mlpackage`
///
/// ไม่มี Xcode จึงไม่มี coremlcompiler: compile ตอนเปิดแอปครั้งแรกด้วย `MLModel.compileModel(at:)`
/// แล้วเก็บ `<name>.mlmodelc` ไว้ข้างกันเพื่อใช้ซ้ำ
/// ถ้าแปลงโมเดลใหม่แล้ว copy `.mlpackage` ทับ ต้องลบ `.mlmodelc` เดิมทิ้งด้วย ไม่งั้นจะใช้ตัวเก่า
enum ModelLoader {
    static func appFolderURL() throws -> URL {
        let applicationSupportURLs: [URL] = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )
        guard let applicationSupportURL: URL = applicationSupportURLs.first else {
            throw FaceEmbeddingModelError.applicationSupportFolderNotFound
        }
        return applicationSupportURL.appending(path: "FaceUnlock")
    }

    static func loadVisionModel(named modelFileName: String) async throws -> VNCoreMLModel {
        let folderURL: URL = try appFolderURL()
        let packageURL: URL = folderURL.appending(path: "\(modelFileName).mlpackage")
        let compiledURL: URL = folderURL.appending(path: "\(modelFileName).mlmodelc")

        if !FileManager.default.fileExists(atPath: compiledURL.path(percentEncoded: false)) {
            let temporaryCompiledURL: URL = try await MLModel.compileModel(at: packageURL)
            try FileManager.default.moveItem(at: temporaryCompiledURL, to: compiledURL)
        }

        let mlModel: MLModel = try MLModel(contentsOf: compiledURL)
        return try VNCoreMLModel(for: mlModel)
    }
}
