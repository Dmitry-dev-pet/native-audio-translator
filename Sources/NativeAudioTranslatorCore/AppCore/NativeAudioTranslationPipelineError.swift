public enum NativeAudioTranslationPipelineError: Error, Equatable, Sendable {
    case unsupportedSubtitleSourceKind(SubtitleSourceKind)
}
