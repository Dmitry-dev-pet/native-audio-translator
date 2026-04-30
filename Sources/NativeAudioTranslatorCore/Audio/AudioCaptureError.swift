public enum AudioCaptureError: Error, Equatable, Sendable {
    case backendUnavailable(String)
    case sourceUnavailable(AudioSourceDescriptor)
    case unsupportedFormat(AudioFrameFormat)
}
