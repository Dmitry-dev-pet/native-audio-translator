import Foundation
@preconcurrency import Vision

public struct VisionOCRRecognizer: OCRRecognizing {
    public init() {}

    public func recognize(
        _ frame: VideoFrame,
        language: LanguageCode,
        region: VideoOCRRegion?
    ) async throws -> [OCRTextChunk] {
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

                let candidates = ((request.results as? [VNRecognizedTextObservation]) ?? [])
                    .compactMap { $0.topCandidates(1).first }
                let text = candidates
                    .map(\.string)
                    .joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                guard text.isEmpty == false else {
                    continuation.resume(returning: [])
                    return
                }

                let averageConfidence = candidates.isEmpty
                    ? nil
                    : candidates.map { Double($0.confidence) }.reduce(0, +) / Double(candidates.count)

                continuation.resume(returning: [
                    OCRTextChunk(
                        text: text,
                        timestamp: frame.timestamp,
                        language: language,
                        sourceFrameId: frame.sourceId,
                        confidence: averageConfidence
                    )
                ])
            }

            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = [language.rawValue]
            if let region, region.applies(to: frame) {
                request.regionOfInterest = region.normalizedRect
            }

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
