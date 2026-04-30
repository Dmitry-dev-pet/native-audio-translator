import Foundation

public protocol TranscriptStabilizing {
    mutating func accept(_ event: TranscriptInputEvent) -> [TranscriptOutputEvent]
    mutating func flush() -> [TranscriptOutputEvent]
}

public struct TranscriptStabilizer: TranscriptStabilizing, Sendable {
    public var config: StabilizationConfig

    private var activeSegment: TranscriptSegment?
    private var lastFinalizedSegment: TranscriptSegment?
    private var lastRestartAt: Date?

    public init(config: StabilizationConfig = StabilizationConfig()) {
        self.config = config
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
        let nextText = Self.preparePartialText(current: current?.sourceText ?? "", incoming: chunk.text)

        guard Self.normalized(nextText).isEmpty == false else {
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

        return [.segmentUpdated(segment)]
    }

    private mutating func acceptFinal(_ chunk: SpeechChunk) -> [TranscriptOutputEvent] {
        let reconciled = Self.reconcile(current: activeSegment?.sourceText ?? "", final: chunk.text)
        var segment = activeSegment ?? TranscriptSegment(
            sourceText: "",
            startedAt: chunk.timestamp,
            language: chunk.language,
            status: .partial
        )

        segment.sourceText = reconciled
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

        if let lastRestartAt, timestamp.timeIntervalSince(lastRestartAt) * 1_000 >= Double(config.restartGapFinalizeMs) {
            return finalize(segment, finalizedAt: timestamp)
        }

        guard durationMs >= config.pauseThresholdMs else {
            return []
        }

        if durationMs >= config.pauseThresholdMs + config.finalizationHoldMs {
            return finalize(segment, finalizedAt: timestamp)
        }

        segment.status = .stabilizing
        activeSegment = segment
        return [.segmentUpdated(segment)]
    }

    private mutating func finalize(_ segment: TranscriptSegment, finalizedAt: Date) -> [TranscriptOutputEvent] {
        let normalizedText = Self.normalized(segment.sourceText)

        guard normalizedText.isEmpty == false else {
            activeSegment = nil
            return [.segmentDropped(reason: .empty)]
        }

        guard normalizedText.count >= config.minCharsForTranslation else {
            activeSegment = nil
            return [.segmentDropped(reason: .belowMinimumLength)]
        }

        if let lastFinalizedSegment, isDuplicate(segment.sourceText, of: lastFinalizedSegment.sourceText) {
            activeSegment = nil
            return [.segmentDropped(reason: .duplicate)]
        }

        var finalized = segment
        finalized.status = .finalized
        finalized.finalizedAt = finalizedAt
        activeSegment = nil
        lastFinalizedSegment = finalized
        return [.segmentFinalized(finalized)]
    }

    private func isDuplicate(_ text: String, of previousText: String) -> Bool {
        let current = Self.normalized(text)
        let previous = Self.normalized(previousText)
        let lengthDelta = abs(current.count - previous.count)

        guard lengthDelta <= config.duplicateTinyLengthDelta else {
            return false
        }

        return Self.similarity(current, previous) >= config.duplicateSimilarityThreshold
    }

    private static func preparePartialText(current: String, incoming: String) -> String {
        let stripped = stripOverlap(current: current, incoming: incoming)
        let joined: String

        if current.isEmpty || stripped.isEmpty {
            joined = current + stripped
        } else if stripped.first?.isPunctuation == true {
            joined = current + stripped
        } else {
            joined = current + " " + stripped
        }

        return removeImmediateRepeatedWords(in: joined)
    }

    private static func reconcile(current: String, final: String) -> String {
        let finalNormalized = normalized(final)
        guard finalNormalized.isEmpty == false else {
            return current
        }

        if similarity(normalized(current), finalNormalized) >= 0.70 {
            return final
        }

        return preparePartialText(current: current, incoming: final)
    }

    private static func stripOverlap(current: String, incoming: String) -> String {
        let currentNormalized = normalized(current)
        let incomingNormalized = normalized(incoming)

        guard currentNormalized.isEmpty == false, incomingNormalized.isEmpty == false else {
            return incoming.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if currentNormalized == incomingNormalized || currentNormalized.hasSuffix(incomingNormalized) {
            return ""
        }

        if incomingNormalized.hasPrefix(currentNormalized) {
            return String(incoming.dropFirst(prefixLength(in: incoming, matchingNormalizedPrefix: currentNormalized)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let currentWords = currentNormalized.split(separator: " ").map(String.init)
        let incomingWords = incomingNormalized.split(separator: " ").map(String.init)
        let maxOverlap = min(currentWords.count, incomingWords.count)

        for overlapSize in stride(from: maxOverlap, through: 1, by: -1) {
            let currentSuffix = Array(currentWords.suffix(overlapSize))
            let incomingPrefix = Array(incomingWords.prefix(overlapSize))

            if currentSuffix == incomingPrefix {
                return incomingWords.dropFirst(overlapSize).joined(separator: " ")
            }
        }

        return incoming.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func prefixLength(in original: String, matchingNormalizedPrefix normalizedPrefix: String) -> Int {
        var normalizedSoFar = ""

        for index in original.indices {
            normalizedSoFar = normalized(String(original[...index]))
            if normalizedSoFar == normalizedPrefix {
                return original.distance(from: original.startIndex, to: original.index(after: index))
            }
        }

        return 0
    }

    private static func removeImmediateRepeatedWords(in text: String) -> String {
        var words = text.split(separator: " ").map(String.init)
        var index = 0

        while index < words.count {
            var removed = false
            let maxRepeatSize = min(3, (words.count - index) / 2)

            guard maxRepeatSize > 0 else {
                index += 1
                continue
            }

            for size in stride(from: maxRepeatSize, through: 1, by: -1) {
                let left = words[index..<index + size].map(normalized)
                let right = words[index + size..<index + size * 2].map(normalized)

                if left == right {
                    words.removeSubrange(index + size..<index + size * 2)
                    removed = true
                    break
                }
            }

            if removed == false {
                index += 1
            }
        }

        return words.joined(separator: " ")
    }

    private static func meaningfulDelta(from oldValue: String, to newValue: String) -> Bool {
        let oldNormalized = normalized(oldValue)
        let newNormalized = normalized(newValue)

        if oldNormalized == newNormalized {
            return false
        }

        if abs(newNormalized.count - oldNormalized.count) >= 2 {
            return true
        }

        return newValue.last?.isPunctuation == true
    }

    private static func normalized(_ value: String) -> String {
        value
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func similarity(_ lhs: String, _ rhs: String) -> Double {
        guard lhs.isEmpty == false || rhs.isEmpty == false else {
            return 1.0
        }

        let maxLength = max(lhs.count, rhs.count)
        guard maxLength > 0 else {
            return 1.0
        }

        let distance = levenshtein(lhs, rhs)
        return 1.0 - Double(distance) / Double(maxLength)
    }

    private static func levenshtein(_ lhs: String, _ rhs: String) -> Int {
        let lhs = Array(lhs)
        let rhs = Array(rhs)

        if lhs.isEmpty {
            return rhs.count
        }

        if rhs.isEmpty {
            return lhs.count
        }

        var previous = Array(0...rhs.count)
        var current = Array(repeating: 0, count: rhs.count + 1)

        for lhsIndex in 1...lhs.count {
            current[0] = lhsIndex

            for rhsIndex in 1...rhs.count {
                let cost = lhs[lhsIndex - 1] == rhs[rhsIndex - 1] ? 0 : 1
                current[rhsIndex] = min(
                    previous[rhsIndex] + 1,
                    current[rhsIndex - 1] + 1,
                    previous[rhsIndex - 1] + cost
                )
            }

            swap(&previous, &current)
        }

        return previous[rhs.count]
    }
}
