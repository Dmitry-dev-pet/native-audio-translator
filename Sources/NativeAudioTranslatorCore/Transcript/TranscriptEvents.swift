import Foundation

public enum TranscriptInputEvent: Equatable, Sendable {
    case speechPartial(SpeechChunk)
    case speechFinal(SpeechChunk)
    case recognitionRestarted(timestamp: Date)
    case audioSilenceWindow(durationMs: Int, timestamp: Date)
}

public enum TranscriptOutputEvent: Equatable, Sendable {
    case segmentUpdated(TranscriptSegment)
    case segmentFinalized(TranscriptSegment)
    case segmentDropped(reason: SegmentDropReason)
}

public enum SegmentDropReason: Equatable, Sendable {
    case empty
    case duplicate
    case belowMinimumLength
}
