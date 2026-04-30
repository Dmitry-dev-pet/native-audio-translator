import Foundation

public struct SpeechChunk: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var text: String
    public var timestamp: Date
    public var status: SpeechChunkStatus
    public var confidence: Double?
    public var language: LanguageCode

    public init(
        id: UUID = UUID(),
        text: String,
        timestamp: Date,
        status: SpeechChunkStatus,
        confidence: Double? = nil,
        language: LanguageCode
    ) {
        self.id = id
        self.text = text
        self.timestamp = timestamp
        self.status = status
        self.confidence = confidence
        self.language = language
    }
}

public enum SpeechChunkStatus: Equatable, Sendable {
    case partial
    case final
}
