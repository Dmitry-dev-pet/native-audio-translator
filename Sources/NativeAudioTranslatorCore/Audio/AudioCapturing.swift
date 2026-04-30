public protocol AudioCapturing: Sendable {
    func availableSources() async throws -> [AudioSourceDescriptor]
    func start(source: AudioSourceDescriptor) async throws -> AsyncStream<AudioFrame>
    func stop() async
}
