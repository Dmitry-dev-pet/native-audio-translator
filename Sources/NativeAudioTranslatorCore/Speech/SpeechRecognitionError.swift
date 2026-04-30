public enum SpeechRecognitionError: Error, Equatable, Sendable {
    case backendUnavailable(String)
    case permissionMissing
    case unsupportedLanguage(LanguageCode)
    case onDeviceRecognitionUnavailable(LanguageCode)
    case recognitionNotStarted
}
