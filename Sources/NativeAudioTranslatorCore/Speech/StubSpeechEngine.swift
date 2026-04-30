public struct StubSpeechEngine: SpeechRecognizing {
    public init() {}

    public func start(language: LanguageCode, mode: ProcessingMode) async throws {
        throw SpeechRecognitionError.backendUnavailable("Speech backend is not configured")
    }

    public func accept(_ frame: AudioFrame) async {}

    public func events() -> AsyncStream<SpeechChunk> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }

    public func lastSessionEnd() async -> SpeechRecognitionSessionEnd? {
        nil
    }

    public func stop() async {}
}
