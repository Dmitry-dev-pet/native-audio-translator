import Foundation

public protocol TranscriptStabilizing {
    mutating func accept(_ event: TranscriptInputEvent) -> [TranscriptOutputEvent]
    mutating func flush() -> [TranscriptOutputEvent]
}

public struct TranscriptStabilizer: TranscriptStabilizing, Sendable {
    public var config: StabilizationConfig

    private var activeSegment: TranscriptSegment?
    private var lastFinalizedSegment: TranscriptSegment?
    private var lastPartialSnapshot: String?
    private var lastRestartAt: Date?
    private var overlapStripper: OverlapStripper
    private var duplicateFilter: DuplicateFilter
    private var finalizationPolicy: FinalizationPolicy

    public init(config: StabilizationConfig = StabilizationConfig()) {
        self.config = config
        self.overlapStripper = OverlapStripper()
        self.duplicateFilter = DuplicateFilter(
            similarityThreshold: config.duplicateSimilarityThreshold,
            tinyLengthDelta: config.duplicateTinyLengthDelta
        )
        self.finalizationPolicy = FinalizationPolicy(config: config)
    }

    public mutating func accept(_ event: TranscriptInputEvent) -> [TranscriptOutputEvent] {
        switch event {
        case let .speechPartial(chunk):
            return acceptPartial(chunk)
        case let .speechFinal(chunk):
            return acceptFinal(chunk)
        case let .recognitionRestarted(timestamp):
            return acceptRestart(timestamp: timestamp)
        case let .audioSilenceWindow(durationMs, timestamp):
            return acceptSilence(durationMs: durationMs, timestamp: timestamp)
        }
    }

    public mutating func flush() -> [TranscriptOutputEvent] {
        guard let activeSegment else {
            return []
        }

        return finalize(activeSegment, finalizedAt: Date())
    }

    private mutating func acceptPartial(_ chunk: SpeechChunk) -> [TranscriptOutputEvent] {
        let current = activeSegment
        let overlappedText: String

        if current == nil, let lastFinalizedSegment {
            overlappedText = overlapStripper.prepareContinuationText(
                previous: lastFinalizedSegment.sourceText,
                incoming: chunk.text
            )
        } else if current != nil, shouldReplaceCurrentPartial(with: chunk.text) {
            overlappedText = chunk.text.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            overlappedText = overlapStripper.preparePartialText(current: current?.sourceText ?? "", incoming: chunk.text)
        }

        let nextText = duplicateFilter.removeImmediateRepeatedWords(in: overlappedText)

        guard TextNormalization.normalized(nextText).isEmpty == false else {
            return []
        }

        if current == nil, let lastFinalizedSegment, duplicateFilter.isDuplicate(nextText, of: lastFinalizedSegment.sourceText) {
            return []
        }

        var segment = current ?? TranscriptSegment(
            sourceText: "",
            startedAt: chunk.timestamp,
            language: chunk.language,
            status: .listening
        )

        guard Self.meaningfulDelta(from: segment.sourceText, to: nextText) else {
            return []
        }

        segment.sourceText = nextText
        segment.status = .partial
        activeSegment = segment
        lastPartialSnapshot = chunk.text

        return [.segmentUpdated(segment)]
    }

    private mutating func acceptFinal(_ chunk: SpeechChunk) -> [TranscriptOutputEvent] {
        let reconciled = duplicateFilter.removeImmediateRepeatedWords(
            in: overlapStripper.reconcile(current: activeSegment?.sourceText ?? "", final: chunk.text)
        )
        var segment = activeSegment ?? TranscriptSegment(
            sourceText: "",
            startedAt: chunk.timestamp,
            language: chunk.language,
            status: .partial
        )

        segment.sourceText = reconciled
        lastPartialSnapshot = nil
        return finalize(segment, finalizedAt: chunk.timestamp)
    }

    private mutating func acceptRestart(timestamp: Date) -> [TranscriptOutputEvent] {
        lastRestartAt = timestamp
        return []
    }

    private mutating func acceptSilence(durationMs: Int, timestamp: Date) -> [TranscriptOutputEvent] {
        guard var segment = activeSegment else {
            return []
        }

        switch finalizationPolicy.silenceAction(durationMs: durationMs, timestamp: timestamp, lastRestartAt: lastRestartAt) {
        case .ignore:
            return []
        case .finalize:
            return finalize(segment, finalizedAt: timestamp)
        case .stabilize:
            segment.status = .stabilizing
            activeSegment = segment
            return [.segmentUpdated(segment)]
        }
    }

    private mutating func finalize(_ segment: TranscriptSegment, finalizedAt: Date) -> [TranscriptOutputEvent] {
        if let dropReason = finalizationPolicy.dropReason(
            for: segment,
            lastFinalizedSegment: lastFinalizedSegment,
            duplicateFilter: duplicateFilter
        ) {
            activeSegment = nil
            return [.segmentDropped(reason: dropReason)]
        }

        var finalized = segment
        finalized.status = .finalized
        finalized.finalizedAt = finalizedAt
        activeSegment = nil
        lastFinalizedSegment = finalized
        lastPartialSnapshot = nil
        return [.segmentFinalized(finalized)]
    }

    private func shouldReplaceCurrentPartial(with incoming: String) -> Bool {
        let incomingNormalized = TextNormalization.normalized(incoming)

        guard incomingNormalized.isEmpty == false else {
            return false
        }

        if let lastPartialSnapshot {
            let previousNormalized = TextNormalization.normalized(lastPartialSnapshot)

            if incomingNormalized.hasPrefix(previousNormalized) {
                return true
            }

            if TextNormalization.similarity(previousNormalized, incomingNormalized) >= 0.55 {
                return true
            }
        }

        if let activeSegment {
            let activeNormalized = TextNormalization.normalized(activeSegment.sourceText)

            if activeNormalized.count > incomingNormalized.count * 3 {
                return true
            }
        }

        return false
    }

    private static func meaningfulDelta(from oldValue: String, to newValue: String) -> Bool {
        let oldNormalized = TextNormalization.normalized(oldValue)
        let newNormalized = TextNormalization.normalized(newValue)

        if oldNormalized == newNormalized {
            return false
        }

        if abs(newNormalized.count - oldNormalized.count) >= 2 {
            return true
        }

        return newValue.last?.isPunctuation == true
    }
}
