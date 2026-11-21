import Vision

enum FaceEmbeddingModel {
    static let modelName: String = "FaceNet-vggface2"

    static func load() async throws -> VNCoreMLModel {
        return try await ModelLoader.loadVisionModel(named: "FaceNet")
    }
}
