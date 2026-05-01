public struct StabilizationConfig: Equatable, Sendable {
    public var pauseThresholdMs: Int
    public var finalizationHoldMs: Int
    public var restartGapFinalizeMs: Int
    public var minCharsForTranslation: Int
    public var timeWindowMs: Int
    public var maxTimeWindowFinalizedChars: Int
    public var maxTimeWindowFinalizedWords: Int
    public var maxWordsPerSegment: Int
    public var segmentTailWords: Int
    public var minWordsBetweenWindows: Int
    public var minWindowIntervalMs: Int
    public var duplicateSimilarityThreshold: Double
    public var duplicateTinyLengthDelta: Int

    public init(
        pauseThresholdMs: Int = 700,
        finalizationHoldMs: Int = 300,
        restartGapFinalizeMs: Int = 900,
        minCharsForTranslation: Int = 3,
        timeWindowMs: Int = 5_000,
        maxTimeWindowFinalizedChars: Int = 220,
        maxTimeWindowFinalizedWords: Int = 36,
        maxWordsPerSegment: Int = 0,
        segmentTailWords: Int = 3,
        minWordsBetweenWindows: Int = 8,
        minWindowIntervalMs: Int = 1_200,
        duplicateSimilarityThreshold: Double = 0.92,
        duplicateTinyLengthDelta: Int = 6
    ) {
        self.pauseThresholdMs = pauseThresholdMs
        self.finalizationHoldMs = finalizationHoldMs
        self.restartGapFinalizeMs = restartGapFinalizeMs
        self.minCharsForTranslation = minCharsForTranslation
        self.timeWindowMs = timeWindowMs
        self.maxTimeWindowFinalizedChars = maxTimeWindowFinalizedChars
        self.maxTimeWindowFinalizedWords = maxTimeWindowFinalizedWords
        self.maxWordsPerSegment = maxWordsPerSegment
        self.segmentTailWords = segmentTailWords
        self.minWordsBetweenWindows = minWordsBetweenWindows
        self.minWindowIntervalMs = minWindowIntervalMs
        self.duplicateSimilarityThreshold = duplicateSimilarityThreshold
        self.duplicateTinyLengthDelta = duplicateTinyLengthDelta
    }
}
