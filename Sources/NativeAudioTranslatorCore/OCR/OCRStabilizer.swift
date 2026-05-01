import Foundation

public protocol OCRStabilizing: Sendable {
    mutating func accept(_ chunk: OCRTextChunk) -> [SubtitleSegment]
    mutating func flush() -> [SubtitleSegment]
}

public struct OCRStabilizer: OCRStabilizing, Sendable {
    public var config: OCRStabilizationConfig

    private var activeSegment: SubtitleSegment?
    private var lastCandidateText = ""
    private var stableFrameCount = 0
    private var lastFinalizedText = ""
    private var sessionStartedAt: Date?

    public init(config: OCRStabilizationConfig = OCRStabilizationConfig()) {
        self.config = config
    }

    public mutating func accept(_ chunk: OCRTextChunk) -> [SubtitleSegment] {
        let text = normalizedDisplayText(chunk.text)
        guard text.isEmpty == false else {
            return []
        }

        if isDuplicateOfLastFinalized(text) {
            return []
        }

        if TextNormalization.normalized(text) == TextNormalization.normalized(lastCandidateText) {
            stableFrameCount += 1
        } else {
            lastCandidateText = text
            stableFrameCount = 1
        }

        var segment = activeSegment ?? SubtitleSegment(
            sourceKind: .videoOCR,
            sourceText: text,
            startedAt: chunk.timestamp,
            timeBucket: timeBucket(for: chunk.timestamp),
            sourceLanguage: chunk.language,
            status: .partial
        )
        segment.sourceText = text
        segment.status = stableFrameCount >= config.minStableFrames ? .stabilizing : .partial
        activeSegment = segment

        if stableFrameCount >= config.finalizeStableFrames {
            return finalize(segment, finalizedAt: chunk.timestamp)
        }

        return [segment]
    }

    public mutating func flush() -> [SubtitleSegment] {
        guard let activeSegment else {
            return []
        }

        return finalize(activeSegment, finalizedAt: Date())
    }

    private mutating func finalize(_ segment: SubtitleSegment, finalizedAt: Date) -> [SubtitleSegment] {
        let text = normalizedDisplayText(segment.sourceText)
        guard text.isEmpty == false, isDuplicateOfLastFinalized(text) == false else {
            activeSegment = nil
            return []
        }

        var finalized = segment
        finalized.sourceText = text
        finalized.status = .finalized
        finalized.finalizedAt = finalizedAt
        activeSegment = nil
        lastFinalizedText = text
        stableFrameCount = 0
        return [finalized]
    }

    private func normalizedDisplayText(_ text: String) -> String {
        text
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func isDuplicateOfLastFinalized(_ text: String) -> Bool {
        let normalizedText = TextNormalization.normalized(text)
        let normalizedFinal = TextNormalization.normalized(lastFinalizedText)

        guard normalizedText.isEmpty == false, normalizedFinal.isEmpty == false else {
            return false
        }

        return normalizedText == normalizedFinal
            || TextNormalization.similarity(normalizedText, normalizedFinal) >= config.duplicateSimilarityThreshold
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
}

public struct OCRStabilizationConfig: Equatable, Sendable {
    public var minStableFrames: Int
    public var finalizeStableFrames: Int
    public var timeWindowMs: Int
    public var duplicateSimilarityThreshold: Double

    public init(
        minStableFrames: Int = 2,
        finalizeStableFrames: Int = 3,
        timeWindowMs: Int = 5_000,
        duplicateSimilarityThreshold: Double = 0.96
    ) {
        self.minStableFrames = minStableFrames
        self.finalizeStableFrames = finalizeStableFrames
        self.timeWindowMs = timeWindowMs
        self.duplicateSimilarityThreshold = duplicateSimilarityThreshold
    }
}
