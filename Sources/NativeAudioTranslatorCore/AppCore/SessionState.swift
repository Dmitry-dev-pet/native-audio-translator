import Foundation

public enum SessionState: Equatable, Sendable {
    case idle
    case requestingPermissions
    case checkingAvailability
    case ready
    case capturing
    case recognizing
    case translating
    case paused
    case stopping
    case error(SessionError)
}

public struct SessionError: Equatable, Sendable {
    public var reason: SessionErrorReason
    public var message: String
    public var recoveryAction: RecoveryAction?

    public init(
        reason: SessionErrorReason,
        message: String,
        recoveryAction: RecoveryAction? = nil
    ) {
        self.reason = reason
        self.message = message
        self.recoveryAction = recoveryAction
    }
}

public enum SessionErrorReason: String, Equatable, Sendable {
    case permissionDenied
    case captureFailed
    case speechUnavailable
    case translationUnavailable
    case modelPackMissing
    case unsupportedLanguagePair
    case engineRuntimeFailure
}
