public actor SystemAudioCapture: AudioCapturing {
    public static let defaultSource = AudioSourceDescriptor(
        id: "system-audio.default",
        displayName: "System Audio"
    )

    public init() {}

    public func availableSources() async throws -> [AudioSourceDescriptor] {
        [Self.defaultSource]
    }

    public func start(source: AudioSourceDescriptor) async throws -> AsyncStream<AudioFrame> {
        guard source == Self.defaultSource else {
            throw AudioCaptureError.sourceUnavailable(source)
        }

        throw AudioCaptureError.backendUnavailable("ScreenCaptureKit audio backend is not implemented yet")
    }

    public func stop() async {}
}
