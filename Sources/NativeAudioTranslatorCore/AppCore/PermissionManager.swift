import CoreGraphics
import Speech

public protocol PermissionManaging: Sendable {
    func requestScreenCaptureAccess() async -> Bool
    func requestSpeechRecognitionAccess() async -> SpeechPermissionStatus
}

public struct ApplePermissionManager: PermissionManaging {
    public init() {}

    public func requestScreenCaptureAccess() async -> Bool {
        CGRequestScreenCaptureAccess()
    }

    public func requestSpeechRecognitionAccess() async -> SpeechPermissionStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: SpeechPermissionStatus(status))
            }
        }
    }
}

public enum SpeechPermissionStatus: Equatable, Sendable {
    case authorized
    case denied
    case restricted
    case notDetermined
    case unknown

    init(_ status: SFSpeechRecognizerAuthorizationStatus) {
        switch status {
        case .authorized:
            self = .authorized
        case .denied:
            self = .denied
        case .restricted:
            self = .restricted
        case .notDetermined:
            self = .notDetermined
        @unknown default:
            self = .unknown
        }
    }
}

public struct StaticPermissionManager: PermissionManaging {
    public var screenCaptureAccess: Bool
    public var speechRecognitionStatus: SpeechPermissionStatus

    public init(
        screenCaptureAccess: Bool = true,
        speechRecognitionStatus: SpeechPermissionStatus = .authorized
    ) {
        self.screenCaptureAccess = screenCaptureAccess
        self.speechRecognitionStatus = speechRecognitionStatus
    }

    public func requestScreenCaptureAccess() async -> Bool {
        screenCaptureAccess
    }

    public func requestSpeechRecognitionAccess() async -> SpeechPermissionStatus {
        speechRecognitionStatus
    }
}
