import Foundation

public protocol TranscriptStabilizing {
    mutating func accept(_ event: TranscriptInputEvent) -> [TranscriptOutputEvent]
    mutating func flush() -> [TranscriptOutputEvent]
}

public struct TranscriptStabilizer: TranscriptStabilizing, Sendable {
    public var config: StabilizationConfig

    private var activeSegment: TranscriptSegment?
    private var lastFinalizedSegment: TranscriptSegment?
    private var recentFinalizedTexts: [String] = []
    private var lastPartialSnapshot: String?
    private var lastRestartAt: Date?
    private var lastWindowedAt: Date?
    private var wordsSinceLastWindow = 0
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

        if let lastFinalizedSegment,
           let continuation = continuationAfterLastFinalized(from: chunk.text, lastFinalizedSegment: lastFinalizedSegment) {
            overlappedText = continuation
        } else if current == nil, let lastFinalizedSegment {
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
        wordsSinceLastWindow = max(wordsSinceLastWindow, wordCount(in: segment.sourceText))

        if let windowed = windowIfNeeded(segment, chunk: chunk) {
            return windowed
        }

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

        let normalizedText = TextNormalization.normalized(segment.sourceText)
        if recentFinalizedTexts.contains(normalizedText) {
            activeSegment = nil
            return [.segmentDropped(reason: .duplicate)]
        }

        var finalized = segment
        finalized.status = .finalized
        finalized.finalizedAt = finalizedAt
        activeSegment = nil
        lastFinalizedSegment = finalized
        rememberFinalizedText(normalizedText)
        lastPartialSnapshot = nil
        return [.segmentFinalized(finalized)]
    }

    private mutating func rememberFinalizedText(_ normalizedText: String) {
        guard normalizedText.isEmpty == false else {
            return
        }

        recentFinalizedTexts.append(normalizedText)

        if recentFinalizedTexts.count > 12 {
            recentFinalizedTexts.removeFirst(recentFinalizedTexts.count - 12)
        }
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

    private func continuationAfterLastFinalized(
        from incoming: String,
        lastFinalizedSegment: TranscriptSegment
    ) -> String? {
        let continuation = overlapStripper.prepareContinuationText(
            previous: lastFinalizedSegment.sourceText,
            incoming: incoming
        )
        let continuationNormalized = TextNormalization.normalized(continuation)
        let incomingNormalized = TextNormalization.normalized(incoming)

        guard continuationNormalized.isEmpty == false,
              continuationNormalized != incomingNormalized
        else {
            return nil
        }

        return continuation
    }

    private mutating func windowIfNeeded(
        _ segment: TranscriptSegment,
        chunk: SpeechChunk
    ) -> [TranscriptOutputEvent]? {
        guard config.maxWordsPerSegment > 0 else {
            return nil
        }

        let words = segment.sourceText.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard words.count > config.maxWordsPerSegment else {
            return nil
        }

        if let lastWindowedAt,
           chunk.timestamp.timeIntervalSince(lastWindowedAt) * 1_000 < Double(config.minWindowIntervalMs),
           wordsSinceLastWindow < config.maxWordsPerSegment + config.minWordsBetweenWindows {
            return nil
        }

        let windowText = words.prefix(config.maxWordsPerSegment).joined(separator: " ")
        let tailStart = max(config.maxWordsPerSegment - config.segmentTailWords, 0)
        let tailText = words.dropFirst(tailStart).joined(separator: " ")

        var window = segment
        window.sourceText = windowText

        if isDuplicateWindow(windowText) {
            activeSegment = segment
            lastPartialSnapshot = chunk.text
            lastWindowedAt = chunk.timestamp
            wordsSinceLastWindow = wordCount(in: segment.sourceText)
            return [.segmentUpdated(segment)]
        }

        let finalized = finalize(window, finalizedAt: chunk.timestamp)
        lastWindowedAt = chunk.timestamp
        wordsSinceLastWindow = 0

        if tailText.isEmpty == false, TextNormalization.normalized(tailText) != TextNormalization.normalized(windowText) {
            let next = TranscriptSegment(
                sourceText: tailText,
                startedAt: chunk.timestamp,
                language: chunk.language,
                status: .partial
            )
            activeSegment = next
            lastPartialSnapshot = tailText
            wordsSinceLastWindow = wordCount(in: tailText)
            return finalized + [.segmentUpdated(next)]
        }

        return finalized
    }

    private func isDuplicateWindow(_ text: String) -> Bool {
        let normalizedText = TextNormalization.normalized(text)

        guard normalizedText.isEmpty == false else {
            return true
        }

        if let lastFinalizedSegment,
           duplicateFilter.isDuplicate(text, of: lastFinalizedSegment.sourceText) {
            return true
        }

        return recentFinalizedTexts.contains(normalizedText)
    }

    private func wordCount(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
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
