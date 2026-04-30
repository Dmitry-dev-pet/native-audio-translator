import Foundation

public actor SessionController: SessionControlling {
    public private(set) var state: SessionState
    public private(set) var availabilityReport: AvailabilityReport?

    private let settingsStore: SettingsStoring
    private let availabilityChecker: AvailabilityChecking
    private let eventLogger: SessionStoring?

    public init(
        settingsStore: SettingsStoring,
        availabilityChecker: AvailabilityChecking,
        eventLogger: SessionStoring? = nil,
        initialState: SessionState = .idle
    ) {
        self.settingsStore = settingsStore
        self.availabilityChecker = availabilityChecker
        self.eventLogger = eventLogger
        self.state = initialState
    }

    public func prepare() async {
        await transition(to: .requestingPermissions, message: "Requesting permissions")
        await transition(to: .checkingAvailability, message: "Checking availability")

        do {
            let settings = try await settingsStore.load()
            let report = await availabilityChecker.report(settings: settings)
            availabilityReport = report

            if let issue = report.blockingIssues.first {
                await transition(
                    to: .error(SessionError(
                        reason: .modelPackMissing,
                        message: issue.message,
                        recoveryAction: issue.recoveryAction
                    )),
                    message: issue.message
                )
            } else {
                await transition(to: .ready, message: "Session is ready")
            }
        } catch {
            await transition(
                to: .error(SessionError(
                    reason: .engineRuntimeFailure,
                    message: error.localizedDescription
                )),
                message: error.localizedDescription
            )
        }
    }

    public func start() async {
        guard state == .ready || state == .paused else {
            return
        }

        await transition(to: .capturing, message: "Capture started")
        await transition(to: .recognizing, message: "Recognition started")
    }

    public func pause() async {
        guard state == .capturing || state == .recognizing || state == .translating else {
            return
        }

        await transition(to: .paused, message: "Session paused")
    }

    public func stop() async {
        guard state != .idle else {
            return
        }

        await transition(to: .stopping, message: "Session stopping")
        await transition(to: .idle, message: "Session stopped")
    }

    private func transition(to nextState: SessionState, message: String) async {
        let previousState = state
        state = nextState

        await eventLogger?.append(SessionEvent(
            timestamp: .now,
            kind: .sessionTransition,
            message: "\(previousState) -> \(nextState): \(message)"
        ))
    }
}
