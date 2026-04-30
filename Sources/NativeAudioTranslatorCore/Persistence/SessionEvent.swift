import Foundation

public struct SessionEvent: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var kind: SessionEventKind
    public var message: String

    public init(
        id: UUID = UUID(),
        timestamp: Date,
        kind: SessionEventKind,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.message = message
    }
}

public enum SessionEventKind: String, Equatable, Sendable {
    case sessionTransition
    case availabilityWarning
    case availabilityBlockingIssue
    case speechModeChanged
    case translationModeChanged
    case engineError
}
