import Foundation

public struct SubtitleSegment: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var sourceKind: SubtitleSourceKind
    public var sourceText: String
    public var translatedText: String?
    public var startedAt: Date
    public var finalizedAt: Date?
    public var timeBucket: Int?
    public var coveredTimeBuckets: [Int]
    public var sourceLanguage: LanguageCode
    public var targetLanguage: LanguageCode?
    public var status: SubtitleSegmentStatus

    public init(
        id: UUID = UUID(),
        sourceKind: SubtitleSourceKind,
        sourceText: String,
        translatedText: String? = nil,
        startedAt: Date,
        finalizedAt: Date? = nil,
        timeBucket: Int? = nil,
        coveredTimeBuckets: [Int] = [],
        sourceLanguage: LanguageCode,
        targetLanguage: LanguageCode? = nil,
        status: SubtitleSegmentStatus
    ) {
        self.id = id
        self.sourceKind = sourceKind
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.startedAt = startedAt
        self.finalizedAt = finalizedAt
        self.timeBucket = timeBucket
        self.coveredTimeBuckets = coveredTimeBuckets.isEmpty
            ? timeBucket.map { [$0] } ?? []
            : coveredTimeBuckets
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.status = status
    }
}

public enum SubtitleSegmentStatus: Equatable, Sendable {
    case partial
    case stabilizing
    case finalized
    case translated
    case warning
    case expired
}
