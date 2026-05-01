public enum OCRError: Error, Equatable, Sendable {
    case missingImageBuffer
    case backendUnavailable(String)
}
