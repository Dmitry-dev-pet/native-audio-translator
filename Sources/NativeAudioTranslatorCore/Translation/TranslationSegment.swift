import Foundation

public struct TranslationSegment: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var sourceSegmentId: UUID
    public var sourceTimeBucket: Int?
    public var coveredTimeBuckets: [Int]
    public var translatedText: String
    public var targetLanguage: LanguageCode
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        sourceSegmentId: UUID,
        sourceTimeBucket: Int? = nil,
        coveredTimeBuckets: [Int] = [],
        translatedText: String,
        targetLanguage: LanguageCode,
        createdAt: Date
    ) {
        self.id = id
        self.sourceSegmentId = sourceSegmentId
        self.sourceTimeBucket = sourceTimeBucket
        self.coveredTimeBuckets = coveredTimeBuckets.isEmpty
            ? sourceTimeBucket.map { [$0] } ?? []
            : coveredTimeBuckets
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
