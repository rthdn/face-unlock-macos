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

@Test("eye aspect ratio is height divided by width of the eye points")
func eyeAspectRatioDividesHeightByWidth() {
    let faceAnalyzer: FaceAnalyzer = FaceAnalyzer()
    // กว้าง 10 (x: 0 ถึง 10) สูง 3 (y: 0 ถึง 3) → 3 ÷ 10 = 0.3
    let eyePoints: [CGPoint] = [
        CGPoint(x: 0, y: 0),
        CGPoint(x: 10, y: 0),
        CGPoint(x: 5, y: 3),
    ]
    let eyeAspectRatio: Double = faceAnalyzer.eyeAspectRatio(eyePoints: eyePoints)
    #expect(abs(eyeAspectRatio - 0.3) < 0.0001)
}

@Test("eye aspect ratio is 0 when the eye has no width")
func eyeAspectRatioOfZeroWidthEye() {
    let faceAnalyzer: FaceAnalyzer = FaceAnalyzer()
    let eyePoints: [CGPoint] = [
        CGPoint(x: 5, y: 0),
        CGPoint(x: 5, y: 3),
    ]
    #expect(faceAnalyzer.eyeAspectRatio(eyePoints: eyePoints) == 0)
}

@Test("eye aspect ratio is 0 when there are no eye points")
func eyeAspectRatioWithoutPoints() {
    let faceAnalyzer: FaceAnalyzer = FaceAnalyzer()
    #expect(faceAnalyzer.eyeAspectRatio(eyePoints: []) == 0)
}
