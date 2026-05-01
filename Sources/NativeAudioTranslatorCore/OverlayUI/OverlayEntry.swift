import Foundation

public struct OverlayEntry: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var source: String
    public var translation: String?
    public var timeBucket: Int?
    public var coveredTimeBuckets: [Int]
    public var displayState: OverlayDisplayState
    public var createdAt: Date
    public var updatedAt: Date
    public var expiresAt: Date?

    public init(
        id: UUID = UUID(),
        source: String,
        translation: String? = nil,
        timeBucket: Int? = nil,
        coveredTimeBuckets: [Int] = [],
        displayState: OverlayDisplayState,
        createdAt: Date,
        updatedAt: Date,
        expiresAt: Date? = nil
    ) {
        self.id = id
        self.source = source
        self.translation = translation
        self.timeBucket = timeBucket
        self.coveredTimeBuckets = coveredTimeBuckets.isEmpty
            ? timeBucket.map { [$0] } ?? []
            : coveredTimeBuckets
        self.displayState = displayState
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.expiresAt = expiresAt
    }
}

public enum OverlayDisplayState: String, Equatable, Sendable {
    case partial
    case stabilizing
    case finalized
    case translated
    case warning
    case expired
}
