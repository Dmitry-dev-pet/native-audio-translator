public protocol OCRRecognizing: Sendable {
    func recognize(
        _ frame: VideoFrame,
        language: LanguageCode,
        region: VideoOCRRegion?
    ) async throws -> [OCRTextChunk]
}

public extension OCRRecognizing {
    func recognize(_ frame: VideoFrame, language: LanguageCode) async throws -> [OCRTextChunk] {
        try await recognize(frame, language: language, region: nil)
    }
}
