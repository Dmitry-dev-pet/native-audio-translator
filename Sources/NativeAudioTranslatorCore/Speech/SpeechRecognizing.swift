public protocol SpeechRecognizing: Sendable {
    func start(language: LanguageCode, mode: ProcessingMode) async throws
    func accept(_ frame: AudioFrame) async
    func events() -> AsyncStream<SpeechChunk>
    func stop() async
}
