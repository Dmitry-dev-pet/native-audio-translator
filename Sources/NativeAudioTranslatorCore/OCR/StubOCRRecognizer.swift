public struct StubOCRRecognizer: OCRRecognizing {
    public init() {}

    public func recognize(
        _ frame: VideoFrame,
        language: LanguageCode,
        region: VideoOCRRegion?
    ) async throws -> [OCRTextChunk] {
        throw OCRError.backendUnavailable("OCR backend is not configured")
    }
}
