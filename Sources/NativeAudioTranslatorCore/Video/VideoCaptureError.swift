public enum VideoCaptureError: Error, Equatable, Sendable {
    case sourceUnavailable(VideoSourceDescriptor)
    case backendUnavailable(String)
    case frameDecodeFailed
}
