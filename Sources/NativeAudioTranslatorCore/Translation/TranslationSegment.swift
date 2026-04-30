import Foundation

public struct TranslationSegment: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var sourceSegmentId: UUID
    public var translatedText: String
    public var targetLanguage: LanguageCode
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        sourceSegmentId: UUID,
        translatedText: String,
        targetLanguage: LanguageCode,
        createdAt: Date
    ) {
        self.id = id
        self.sourceSegmentId = sourceSegmentId
        self.translatedText = translatedText
        self.targetLanguage = targetLanguage
        self.createdAt = createdAt
    }
}

public enum TranslationAvailability: Equatable, Sendable {
    case onDevice
    case networkFallbackAvailable
    case unavailable(reason: String)
}
