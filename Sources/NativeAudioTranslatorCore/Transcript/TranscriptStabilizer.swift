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
    private var lastFinalizedSpeechSnapshot: String?
    private var lastRestartAt: Date?
    private var lastWindowedAt: Date?
    private var sessionStartedAt: Date?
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

        return finalize(activeSegment, finalizedAt: Date(), rawSpeechSnapshot: lastPartialSnapshot)
    }

    private mutating func acceptPartial(_ chunk: SpeechChunk) -> [TranscriptOutputEvent] {
        let current = activeSegment
        let overlappedText: String

        if let continuation = continuationAfterLastFinalizedSpeechSnapshot(from: chunk.text) {
            overlappedText = continuation
        } else if let lastFinalizedSegment,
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

        var segment = current ?? makeSegment(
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

        if let windowed = timeWindowIfNeeded(segment, chunk: chunk) {
            return windowed
        }

        if let windowed = wordWindowIfNeeded(segment, chunk: chunk) {
            return windowed
        }

        return [.segmentUpdated(segment)]
    }

    private mutating func acceptFinal(_ chunk: SpeechChunk) -> [TranscriptOutputEvent] {
        let reconciled = duplicateFilter.removeImmediateRepeatedWords(
            in: overlapStripper.reconcile(current: activeSegment?.sourceText ?? "", final: chunk.text)
        )
        var segment = activeSegment ?? makeSegment(
            startedAt: chunk.timestamp,
            language: chunk.language,
            status: .partial
        )

        segment.sourceText = reconciled
        lastPartialSnapshot = nil
        return finalize(segment, finalizedAt: chunk.timestamp, rawSpeechSnapshot: chunk.text)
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
            return finalize(segment, finalizedAt: timestamp, rawSpeechSnapshot: lastPartialSnapshot)
        case .stabilize:
            segment.status = .stabilizing
            activeSegment = segment
            return [.segmentUpdated(segment)]
        }
    }

    private mutating func finalize(
        _ segment: TranscriptSegment,
        finalizedAt: Date,
        rawSpeechSnapshot: String? = nil
    ) -> [TranscriptOutputEvent] {
        var candidate = segment
        if let lastFinalizedSegment {
            if isContainedDuplicate(candidate.sourceText, in: lastFinalizedSegment.sourceText) {
                activeSegment = nil
                rememberFinalizedSpeechSnapshot(rawSpeechSnapshot)
                return [.segmentDropped(reason: .duplicate)]
            }

            candidate.sourceText = trimFinalizedOverlap(
                candidate.sourceText,
                previous: lastFinalizedSegment.sourceText
            )
        }

        candidate.sourceText = limitTimeWindowFinalizedText(candidate.sourceText)

        if let dropReason = finalizationPolicy.dropReason(
            for: candidate,
            lastFinalizedSegment: lastFinalizedSegment,
            duplicateFilter: duplicateFilter
        ) {
            activeSegment = nil
            rememberFinalizedSpeechSnapshot(rawSpeechSnapshot)
            return [.segmentDropped(reason: dropReason)]
        }

        let normalizedText = TextNormalization.normalized(candidate.sourceText)
        if recentFinalizedTexts.contains(normalizedText) {
            activeSegment = nil
            rememberFinalizedSpeechSnapshot(rawSpeechSnapshot)
            return [.segmentDropped(reason: .duplicate)]
        }

        if let lastFinalizedSegment,
           isContainedDuplicate(candidate.sourceText, in: lastFinalizedSegment.sourceText) {
            activeSegment = nil
            rememberFinalizedSpeechSnapshot(rawSpeechSnapshot)
            return [.segmentDropped(reason: .duplicate)]
        }

        var finalized = candidate
        finalized.status = .finalized
        finalized.finalizedAt = finalizedAt
        activeSegment = nil
        lastFinalizedSegment = finalized
        rememberFinalizedText(normalizedText)
        rememberFinalizedSpeechSnapshot(rawSpeechSnapshot)
        lastPartialSnapshot = nil
        return [.segmentFinalized(finalized)]
    }

    private func trimFinalizedOverlap(_ text: String, previous: String) -> String {
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let previousWords = previous.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let normalizedPreviousWords = previousWords.map(TextNormalization.normalized)
        let maxOverlap = min(words.count, previousWords.count, 16)

        guard maxOverlap > 0 else {
            return text
        }

        for overlapSize in stride(from: maxOverlap, through: 3, by: -1) {
            let currentHead = words.prefix(overlapSize).map(TextNormalization.normalized)
            let previousTail = normalizedPreviousWords.suffix(overlapSize)

            if Array(previousTail) == currentHead {
                let trimmed = words.dropFirst(overlapSize).joined(separator: " ")
                return trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        for overlapSize in stride(from: maxOverlap, through: 4, by: -1) {
            let currentHead = words.prefix(overlapSize).map(TextNormalization.normalized)

            for start in 0...max(previousWords.count - overlapSize, 0) {
                let previousSlice = Array(normalizedPreviousWords[start..<start + overlapSize])
                if previousSlice == currentHead {
                    let trimmed = words.dropFirst(overlapSize).joined(separator: " ")
                    return trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }

        return text
    }

    private func limitTimeWindowFinalizedText(_ text: String) -> String {
        guard config.timeWindowMs > 0 else {
            return text
        }

        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let maxWords = config.maxTimeWindowFinalizedWords
        let maxChars = config.maxTimeWindowFinalizedChars

        guard (maxWords > 0 && words.count > maxWords) || (maxChars > 0 && text.count > maxChars) else {
            return text
        }

        var selected: [String] = []
        var selectedLength = 0

        for word in words.reversed() {
            let nextLength = selectedLength + word.count + (selected.isEmpty ? 0 : 1)
            if maxWords > 0, selected.count >= maxWords {
                break
            }

            if maxChars > 0, nextLength > maxChars, selected.isEmpty == false {
                break
            }

            selected.append(word)
            selectedLength = nextLength
        }

        let limited = selected.reversed().joined(separator: " ")
        return limited.isEmpty ? text : limited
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

    private mutating func rememberFinalizedSpeechSnapshot(_ snapshot: String?) {
        guard let snapshot,
              TextNormalization.normalized(snapshot).isEmpty == false
        else {
            return
        }

        lastFinalizedSpeechSnapshot = snapshot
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

    private func continuationAfterLastFinalizedSpeechSnapshot(from incoming: String) -> String? {
        guard config.timeWindowMs > 0 else {
            return nil
        }

        guard let lastFinalizedSpeechSnapshot else {
            return nil
        }

        let continuation = accumulatedSnapshotContinuation(
            previous: lastFinalizedSpeechSnapshot,
            incoming: incoming
        ) ?? overlapStripper.prepareContinuationText(
            previous: lastFinalizedSpeechSnapshot,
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

    private func accumulatedSnapshotContinuation(previous: String, incoming: String) -> String? {
        let previousWords = previous.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let incomingWords = incoming.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let previousNormalized = previousWords.map(TextNormalization.normalized)
        let incomingNormalized = incomingWords.map(TextNormalization.normalized)
        let maxOverlap = min(previousWords.count, incomingWords.count - 1, 40)

        guard maxOverlap >= 4 else {
            return nil
        }

        for overlapSize in stride(from: maxOverlap, through: 4, by: -1) {
            let previousTail = Array(previousNormalized.suffix(overlapSize))
            let lastStart = incomingWords.count - overlapSize - 1

            guard lastStart >= 0 else {
                continue
            }

            for start in 0...lastStart {
                let incomingSlice = Array(incomingNormalized[start..<start + overlapSize])

                if incomingSlice == previousTail {
                    let tail = incomingWords.dropFirst(start + overlapSize).joined(separator: " ")
                    let normalizedTail = TextNormalization.normalized(tail)

                    if normalizedTail.isEmpty == false {
                        return tail
                    }
                }
            }
        }

        return nil
    }

    private mutating func timeWindowIfNeeded(
        _ segment: TranscriptSegment,
        chunk: SpeechChunk
    ) -> [TranscriptOutputEvent]? {
        guard config.timeWindowMs > 0 else {
            return nil
        }

        let elapsedMs = chunk.timestamp.timeIntervalSince(segment.startedAt) * 1_000
        guard elapsedMs >= Double(config.timeWindowMs) else {
            return nil
        }

        lastWindowedAt = chunk.timestamp
        wordsSinceLastWindow = 0
        return finalize(segment, finalizedAt: chunk.timestamp, rawSpeechSnapshot: chunk.text)
    }

    private mutating func wordWindowIfNeeded(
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

        let finalized = finalize(window, finalizedAt: chunk.timestamp, rawSpeechSnapshot: chunk.text)
        lastWindowedAt = chunk.timestamp
        wordsSinceLastWindow = 0

        if tailText.isEmpty == false, TextNormalization.normalized(tailText) != TextNormalization.normalized(windowText) {
            let next = makeSegment(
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

        if let lastFinalizedSegment,
           isContainedDuplicate(text, in: lastFinalizedSegment.sourceText) {
            return true
        }

        return recentFinalizedTexts.contains(normalizedText)
    }

    private func isContainedDuplicate(_ text: String, in previous: String) -> Bool {
        let normalizedText = TextNormalization.normalized(text)
        let normalizedPrevious = TextNormalization.normalized(previous)

        guard normalizedText.count >= 24 else {
            return false
        }

        return normalizedPrevious.contains(normalizedText)
    }

    private func wordCount(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    private mutating func makeSegment(
        sourceText: String = "",
        startedAt: Date,
        language: LanguageCode,
        status: TranscriptSegmentStatus
    ) -> TranscriptSegment {
        TranscriptSegment(
            sourceText: sourceText,
            startedAt: startedAt,
            timeBucket: timeBucket(for: startedAt),
            language: language,
            status: status
        )
    }

    private mutating func timeBucket(for timestamp: Date) -> Int? {
        guard config.timeWindowMs > 0 else {
            return nil
        }

        if sessionStartedAt == nil {
            sessionStartedAt = timestamp
        }

        guard let sessionStartedAt else {
            return nil
        }

        let elapsedMs = max(timestamp.timeIntervalSince(sessionStartedAt) * 1_000, 0)
        return Int(elapsedMs / Double(config.timeWindowMs))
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
