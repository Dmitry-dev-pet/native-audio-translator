public enum SpeechRecognitionSessionEnd: Equatable, Sendable {
    case stopped
    case noSpeechDetected
    case dictationDisabled
    case failed(String)

    public var isRecoverable: Bool {
        self == .noSpeechDetected
    }
}
