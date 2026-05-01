import CoreGraphics
import Foundation
import Speech

public struct AppleAvailabilityChecker: AvailabilityChecking {
    public init() {}

    public func report(settings: UserSettings) async -> AvailabilityReport {
        var blockingIssues: [AvailabilityIssue] = []
        var warnings: [AvailabilityIssue] = []

        let captureStatus = captureAvailability(blockingIssues: &blockingIssues)
        let speechStatus = settings.subtitleSourceKind == .audioSpeech
            ? speechAvailability(
                settings: settings,
                blockingIssues: &blockingIssues,
                warnings: &warnings
            )
            : .onDevice
        let translationStatus = translationAvailability(
            settings: settings,
            blockingIssues: &blockingIssues,
            warnings: &warnings
        )

        return AvailabilityReport(
            captureStatus: captureStatus,
            speechStatus: speechStatus,
            translationStatus: translationStatus,
            blockingIssues: blockingIssues,
            warnings: warnings
        )
    }

    private func captureAvailability(blockingIssues: inout [AvailabilityIssue]) -> CaptureAvailability {
        guard CGPreflightScreenCaptureAccess() else {
            blockingIssues.append(AvailabilityIssue(
                code: .screenCapturePermissionMissing,
                message: "Нет разрешения Screen Recording для захвата системного аудио.",
                recoveryAction: .openSystemSettings
            ))
            return .permissionRequired
        }

        return .available
    }

    private func speechAvailability(
        settings: UserSettings,
        blockingIssues: inout [AvailabilityIssue],
        warnings: inout [AvailabilityIssue]
    ) -> SpeechAvailability {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            break
        case .notDetermined:
            warnings.append(AvailabilityIssue(
                code: .speechPermissionMissing,
                message: "Разрешение Speech Recognition ещё не запрошено.",
                recoveryAction: .openSystemSettings
            ))
        case .denied, .restricted:
            blockingIssues.append(AvailabilityIssue(
                code: .speechPermissionMissing,
                message: "Нет разрешения Speech Recognition.",
                recoveryAction: .openSystemSettings
            ))
            return .unavailable(reason: "Speech Recognition permission is missing")
        @unknown default:
            blockingIssues.append(AvailabilityIssue(
                code: .speechPermissionMissing,
                message: "Неизвестный статус разрешения Speech Recognition.",
                recoveryAction: .openSystemSettings
            ))
            return .unavailable(reason: "Unknown Speech Recognition authorization status")
        }

        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: settings.sourceLanguage.rawValue))
        guard let recognizer else {
            blockingIssues.append(AvailabilityIssue(
                code: .onDeviceSpeechMissing,
                message: "Speech Recognition не поддерживает выбранный source language.",
                recoveryAction: .changeLanguage
            ))
            return .unavailable(reason: "Unsupported source language")
        }

        if recognizer.supportsOnDeviceRecognition {
            return .onDevice
        }

        if settings.processingMode == .offlineOnly {
            blockingIssues.append(AvailabilityIssue(
                code: .onDeviceSpeechMissing,
                message: "Для выбранного source language нет локальной Speech модели.",
                recoveryAction: .downloadLanguagePack(language: settings.sourceLanguage)
            ))
            return .unavailable(reason: "On-device speech model is missing")
        }

        warnings.append(AvailabilityIssue(
            code: .onDeviceSpeechMissing,
            message: "Локальная Speech модель недоступна, может потребоваться network fallback.",
            recoveryAction: .allowNetworkFallback
        ))
        return .networkFallbackAvailable
    }

    private func translationAvailability(
        settings: UserSettings,
        blockingIssues: inout [AvailabilityIssue],
        warnings: inout [AvailabilityIssue]
    ) -> TranslationAvailability {
        if settings.processingMode == .offlineOnly {
            warnings.append(AvailabilityIssue(
                code: .translationPackMissing,
                message: "Проверка локального Translation language pack ещё не реализована.",
                recoveryAction: .downloadLanguagePack(language: settings.targetLanguage)
            ))
            return .unavailable(reason: "Translation pack availability check is not implemented yet")
        }

        warnings.append(AvailabilityIssue(
            code: .translationPackMissing,
            message: "Translation availability пока проверяется консервативно до подключения Apple Translation backend.",
            recoveryAction: nil
        ))
        return .networkFallbackAvailable
    }
}
