public enum TranslationError: Error, Equatable, Sendable {
    case backendUnavailable(String)
    case unsupportedLanguagePair(source: LanguageCode, target: LanguageCode)
    case emptySourceText
}
