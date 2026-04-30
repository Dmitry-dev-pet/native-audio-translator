public enum SpeechRecognitionError: Error, Equatable, Sendable {
    case backendUnavailable(String)
    case unsupportedLanguage(LanguageCode)
    case recognitionNotStarted
}
