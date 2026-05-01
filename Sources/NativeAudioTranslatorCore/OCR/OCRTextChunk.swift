import Foundation

public struct OCRTextChunk: Equatable, Sendable {
    public var text: String
    public var timestamp: Date
    public var language: LanguageCode
    public var sourceFrameId: String?
    public var confidence: Double?

    public init(
        text: String,
        timestamp: Date,
        language: LanguageCode,
        sourceFrameId: String? = nil,
        confidence: Double? = nil
    ) {
        self.text = text
        self.timestamp = timestamp
        self.language = language
        self.sourceFrameId = sourceFrameId
        self.confidence = confidence
    }
}
