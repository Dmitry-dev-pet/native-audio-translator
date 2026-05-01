import Foundation

public struct UserSettings: Equatable, Sendable {
    public var sourceLanguage: LanguageCode
    public var targetLanguage: LanguageCode
    public var subtitleSourceKind: SubtitleSourceKind
    public var processingMode: ProcessingMode
    public var pauseThresholdMs: Int
    public var subtitleExpiryMs: Int
    public var maxVisibleEntries: Int
    public var sourceMaxLines: Int
    public var translationMaxLines: Int
    public var videoOCRRegion: VideoOCRRegion?

    public init(
        sourceLanguage: LanguageCode,
        targetLanguage: LanguageCode,
        subtitleSourceKind: SubtitleSourceKind = .audioSpeech,
        processingMode: ProcessingMode = .preferOnDevice,
        pauseThresholdMs: Int = 700,
        subtitleExpiryMs: Int = 6_000,
        maxVisibleEntries: Int = 0,
        sourceMaxLines: Int = 2,
        translationMaxLines: Int = 3,
        videoOCRRegion: VideoOCRRegion? = nil
    ) {
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.subtitleSourceKind = subtitleSourceKind
        self.processingMode = processingMode
        self.pauseThresholdMs = pauseThresholdMs
        self.subtitleExpiryMs = subtitleExpiryMs
        self.maxVisibleEntries = maxVisibleEntries
        self.sourceMaxLines = sourceMaxLines
        self.translationMaxLines = translationMaxLines
        self.videoOCRRegion = videoOCRRegion
    }
}

public enum ProcessingMode: String, Equatable, Sendable {
    case preferOnDevice
    case allowNetworkFallback
    case offlineOnly
}

public struct LanguageCode: RawRepresentable, Hashable, Codable, Sendable {
    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}
