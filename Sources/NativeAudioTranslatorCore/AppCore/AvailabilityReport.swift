import Foundation

public struct AvailabilityReport: Equatable, Sendable {
    public var captureStatus: CaptureAvailability
    public var speechStatus: SpeechAvailability
    public var translationStatus: TranslationAvailability
    public var blockingIssues: [AvailabilityIssue]
    public var warnings: [AvailabilityIssue]

    public init(
        captureStatus: CaptureAvailability,
        speechStatus: SpeechAvailability,
        translationStatus: TranslationAvailability,
        blockingIssues: [AvailabilityIssue] = [],
        warnings: [AvailabilityIssue] = []
    ) {
        self.captureStatus = captureStatus
        self.speechStatus = speechStatus
        self.translationStatus = translationStatus
        self.blockingIssues = blockingIssues
        self.warnings = warnings
    }

    public var canStartSession: Bool {
        blockingIssues.isEmpty
    }
}

public enum CaptureAvailability: Equatable, Sendable {
    case available
    case permissionRequired
    case unavailable(reason: String)
}

public enum SpeechAvailability: Equatable, Sendable {
    case onDevice
    case networkFallbackAvailable
    case unavailable(reason: String)
}

public struct AvailabilityIssue: Equatable, Sendable {
    public var code: AvailabilityIssueCode
    public var message: String
    public var recoveryAction: RecoveryAction?

    public init(
        code: AvailabilityIssueCode,
        message: String,
        recoveryAction: RecoveryAction? = nil
    ) {
        self.code = code
        self.message = message
        self.recoveryAction = recoveryAction
    }
}

public enum AvailabilityIssueCode: String, Equatable, Sendable {
    case screenCapturePermissionMissing
    case speechPermissionMissing
    case onDeviceSpeechMissing
    case translationPackMissing
    case unsupportedLanguagePair
    case unsupportedSystemVersion
    case captureUnavailable
}

public enum RecoveryAction: Equatable, Sendable {
    case openSystemSettings
    case downloadLanguagePack(language: LanguageCode)
    case changeLanguage
    case allowNetworkFallback
}
