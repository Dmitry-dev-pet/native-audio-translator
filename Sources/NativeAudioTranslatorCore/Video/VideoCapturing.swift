public protocol VideoCapturing: Sendable {
    func availableSources() async throws -> [VideoSourceDescriptor]
    func start(source: VideoSourceDescriptor) async throws -> AsyncStream<VideoFrame>
    func stop() async
}

public struct VideoSourceDescriptor: Equatable, Sendable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}
