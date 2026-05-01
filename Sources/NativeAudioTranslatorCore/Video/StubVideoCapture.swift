public struct StubVideoCapture: VideoCapturing {
    public static let defaultSource = VideoSourceDescriptor(
        id: "stub.video.display.default",
        name: "Stub Display"
    )

    public init() {}

    public func availableSources() async throws -> [VideoSourceDescriptor] {
        [Self.defaultSource]
    }

    public func start(source: VideoSourceDescriptor) async throws -> AsyncStream<VideoFrame> {
        guard source == Self.defaultSource else {
            throw VideoCaptureError.sourceUnavailable(source)
        }

        throw VideoCaptureError.backendUnavailable("Video capture backend is not configured")
    }

    public func stop() async {}
}
