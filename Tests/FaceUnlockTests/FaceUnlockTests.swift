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
