public protocol OCRRecognizing: Sendable {
    func recognize(_ frame: VideoFrame, language: LanguageCode) async throws -> [OCRTextChunk]
}
