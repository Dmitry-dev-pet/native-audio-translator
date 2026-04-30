public struct AppleSpeechEngine: SpeechRecognizing {
    public init() {}

    public func start(language: LanguageCode, mode: ProcessingMode) async throws {
        throw SpeechRecognitionError.backendUnavailable("Apple Speech backend is not implemented yet")
    }

    public func accept(_ frame: AudioFrame) async {}

    public func events() -> AsyncStream<SpeechChunk> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }

    public func stop() async {}
}
