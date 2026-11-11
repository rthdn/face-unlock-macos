import Vision

final class FaceAnalyzer {

    var analyzedFrameCount: Int = 0

    func analyze(sampleBuffer: CMSampleBuffer) {
        analyzedFrameCount += 1

        let faceLandmarksRequest: VNDetectFaceLandmarksRequest = VNDetectFaceLandmarksRequest()

        let requestHandler: VNImageRequestHandler = VNImageRequestHandler(
            cmSampleBuffer: sampleBuffer,
            orientation: .up,
            options: [:]
        )

        do {
            try requestHandler.perform([faceLandmarksRequest])
            let faceObservations: [VNFaceObservation] = faceLandmarksRequest.results ?? []
            if analyzedFrameCount % 15 == 0 {
                print("faces:", faceObservations.count)
            }
        } catch {
            print(error)
            return
        }
    }
}
