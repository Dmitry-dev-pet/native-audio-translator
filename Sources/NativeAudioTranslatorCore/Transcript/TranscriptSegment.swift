import Foundation

public struct TranscriptSegment: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var sourceText: String
    public var startedAt: Date
    public var finalizedAt: Date?
    public var timeBucket: Int?
    public var coveredTimeBuckets: [Int]
    public var language: LanguageCode
    public var status: TranscriptSegmentStatus

    public init(
        id: UUID = UUID(),
        sourceText: String,
        startedAt: Date,
        finalizedAt: Date? = nil,
        timeBucket: Int? = nil,
        coveredTimeBuckets: [Int] = [],
        language: LanguageCode,
        status: TranscriptSegmentStatus
    ) {
        self.id = id
        self.sourceText = sourceText
        self.startedAt = startedAt
        self.finalizedAt = finalizedAt
        self.timeBucket = timeBucket
        self.coveredTimeBuckets = coveredTimeBuckets.isEmpty
            ? timeBucket.map { [$0] } ?? []
            : coveredTimeBuckets
        self.language = language
        self.status = status
    }
}

public enum TranscriptSegmentStatus: Equatable, Sendable {
    case listening
    case partial
    case stabilizing
    case finalized
    case translating
    case translated
    case expired
    case dropped
}
