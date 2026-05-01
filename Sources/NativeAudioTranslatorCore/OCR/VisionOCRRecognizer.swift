import Foundation
@preconcurrency import Vision

public struct VisionOCRRecognizer: OCRRecognizing {
    public init() {}

    public func recognize(
        _ frame: VideoFrame,
        language: LanguageCode,
        region: VideoOCRRegion?
    ) async throws -> [OCRTextChunk] {
        guard frame.pixelBuffer != nil || frame.cgImage != nil else {
            throw OCRError.missingImageBuffer
        }

        let imageBox = SendableOCRImage(pixelBuffer: frame.pixelBuffer, cgImage: frame.cgImage)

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

            request.recognitionLevel = .fast
            request.usesLanguageCorrection = true
            request.recognitionLanguages = [language.rawValue]
            if let region, region.applies(to: frame) {
                request.regionOfInterest = region.normalizedRect
                RuntimeLog.append("visionOCR.region source=\(region.sourceId) rect=\(region.normalizedRect)")
            } else {
                RuntimeLog.append("visionOCR.region fullScreen source=\(frame.sourceId)")
            }

            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let handler: VNImageRequestHandler
                    if let pixelBuffer = imageBox.pixelBuffer {
                        handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up)
                    } else if let cgImage = imageBox.cgImage {
                        handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
                    } else {
                        throw OCRError.missingImageBuffer
                    }
                    try handler.perform([request])
                } catch {
                    continuation.resume(throwing: OCRError.backendUnavailable(error.localizedDescription))
                }
            }
        }
    }
}

private final class SendableOCRImage: @unchecked Sendable {
    let pixelBuffer: CVPixelBuffer?
    let cgImage: CGImage?

    init(pixelBuffer: CVPixelBuffer?, cgImage: CGImage?) {
        self.pixelBuffer = pixelBuffer
        self.cgImage = cgImage
    }
}
