public protocol AudioCaptureBackend: Sendable {
    func availableSources() async throws -> [AudioSourceDescriptor]
    func start(source: AudioSourceDescriptor) async throws -> AsyncStream<AudioFrame>
    func stop() async
}

public struct StubAudioCaptureBackend: AudioCaptureBackend {
    public init() {}

    public func availableSources() async throws -> [AudioSourceDescriptor] {
        [SystemAudioCapture.defaultSource]
    }

    public func start(source: AudioSourceDescriptor) async throws -> AsyncStream<AudioFrame> {
        guard source == SystemAudioCapture.defaultSource else {
            throw AudioCaptureError.sourceUnavailable(source)
        }

        throw AudioCaptureError.backendUnavailable("Audio capture backend is not configured")
    }

    public func stop() async {}
}
