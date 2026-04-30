public actor SystemAudioCapture: AudioCapturing {
    public static let defaultSource = AudioSourceDescriptor(
        id: "system-audio.default",
        displayName: "System Audio"
    )

    private let backend: any AudioCaptureBackend

    public init(backend: any AudioCaptureBackend = StubAudioCaptureBackend()) {
        self.backend = backend
    }

    public func availableSources() async throws -> [AudioSourceDescriptor] {
        try await backend.availableSources()
    }

    public func start(source: AudioSourceDescriptor) async throws -> AsyncStream<AudioFrame> {
        try await backend.start(source: source)
    }

    public func stop() async {
        await backend.stop()
    }
}
