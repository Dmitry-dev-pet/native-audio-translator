public struct StaticAvailabilityChecker: AvailabilityChecking, Sendable {
    private let availabilityReport: AvailabilityReport

    public init(availabilityReport: AvailabilityReport) {
        self.availabilityReport = availabilityReport
    }

    public func report(settings: UserSettings) async -> AvailabilityReport {
        availabilityReport
    }
}
