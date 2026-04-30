import Foundation

public struct FinalizationPolicy: Sendable {
    public var config: StabilizationConfig

    public init(config: StabilizationConfig) {
        self.config = config
    }

    public func silenceAction(
        durationMs: Int,
        timestamp: Date,
        lastRestartAt: Date?
    ) -> SilenceAction {
        if let lastRestartAt, timestamp.timeIntervalSince(lastRestartAt) * 1_000 >= Double(config.restartGapFinalizeMs) {
            return .finalize
        }

        guard durationMs >= config.pauseThresholdMs else {
            return .ignore
        }

        if durationMs >= config.pauseThresholdMs + config.finalizationHoldMs {
            return .finalize
        }

        return .stabilize
    }

    public func dropReason(
        for segment: TranscriptSegment,
        lastFinalizedSegment: TranscriptSegment?,
        duplicateFilter: DuplicateFilter
    ) -> SegmentDropReason? {
        let normalizedText = TextNormalization.normalized(segment.sourceText)

        guard normalizedText.isEmpty == false else {
            return .empty
        }

        guard normalizedText.count >= config.minCharsForTranslation else {
            return .belowMinimumLength
        }

        if let lastFinalizedSegment, duplicateFilter.isDuplicate(segment.sourceText, of: lastFinalizedSegment.sourceText) {
            return .duplicate
        }

        return nil
    }
}

public enum SilenceAction: Equatable, Sendable {
    case ignore
    case stabilize
    case finalize
}
