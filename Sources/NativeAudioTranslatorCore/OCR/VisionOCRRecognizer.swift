import Foundation
@preconcurrency import Vision

public struct VisionOCRRecognizer: OCRRecognizing {
    public init() {}

    public func recognize(_ frame: VideoFrame, language: LanguageCode) async throws -> [OCRTextChunk] {
        guard let pixelBuffer = frame.pixelBuffer else {
            throw OCRError.missingImageBuffer
        }

        let pixelBufferBox = SendablePixelBuffer(pixelBuffer)

        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: OCRError.backendUnavailable(error.localizedDescription))
                    return
                }

                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                let chunks = observations.compactMap { observation -> OCRTextChunk? in
                    guard let candidate = observation.topCandidates(1).first else {
                        return nil
                    }

                    return OCRTextChunk(
                        text: candidate.string,
                        timestamp: frame.timestamp,
                        language: language,
                        sourceFrameId: frame.sourceId,
                        confidence: Double(candidate.confidence)
                    )
                }

                continuation.resume(returning: chunks)
            }

            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = [language.rawValue]

            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let handler = VNImageRequestHandler(cvPixelBuffer: pixelBufferBox.value, orientation: .up)
                    try handler.perform([request])
                } catch {
                    continuation.resume(throwing: OCRError.backendUnavailable(error.localizedDescription))
                }
            }
        }
    }
}

private final class SendablePixelBuffer: @unchecked Sendable {
    let value: CVPixelBuffer

    init(_ value: CVPixelBuffer) {
        self.value = value
    }
}
