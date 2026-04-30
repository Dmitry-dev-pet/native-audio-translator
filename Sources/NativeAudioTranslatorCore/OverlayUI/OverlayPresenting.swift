import Foundation

public protocol OverlayPresenting: Sendable {
    mutating func accept(_ event: OverlayInputEvent) -> [OverlayEntry]
    mutating func expire(now: Date) -> [OverlayEntry]
}

public enum OverlayInputEvent: Equatable, Sendable {
    case transcriptUpdated(TranscriptSegment)
    case transcriptFinalized(TranscriptSegment)
    case translationCompleted(TranslationSegment, source: TranscriptSegment)
    case warning(String)
}
