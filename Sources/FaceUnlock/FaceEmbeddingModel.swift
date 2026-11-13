import CoreML
import Vision

enum FaceEmbeddingModelError: Error {
    case applicationSupportFolderNotFound
}

enum FaceEmbeddingModel {
    static let modelName: String = "FaceNet-vggface2"
    
    static func load() async throws -> VNCoreMLModel {
        let applicationSupportURLs: [URL] = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )
        guard let applicationSupportURL: URL = applicationSupportURLs.first else {
            throw FaceEmbeddingModelError.applicationSupportFolderNotFound
        }
        let appFolderURL: URL = applicationSupportURL.appending(path: "FaceUnlock")
        let packageURL: URL = appFolderURL.appending(path: "FaceNet.mlpackage")
        let compiledURL: URL = appFolderURL.appending(path: "FaceNet.mlmodelc")

        // compile ครั้งแรกครั้งเดียว แล้วเก็บไว้ใช้ซ้ำ
        // ถ้าแปลงโมเดลใหม่แล้ว copy .mlpackage ทับ ต้องลบ .mlmodelc ทิ้งด้วย
        if !FileManager.default.fileExists(atPath: compiledURL.path(percentEncoded: false)) {
            let temporaryCompiledURL: URL = try await MLModel.compileModel(at: packageURL)
            try FileManager.default.moveItem(at: temporaryCompiledURL, to: compiledURL)
        }

        let mlModel: MLModel = try MLModel(contentsOf: compiledURL)
        return try VNCoreMLModel(for: mlModel)
    }
}
