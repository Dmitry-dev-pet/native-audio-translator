public protocol SessionControlling: Sendable {
    func prepare() async
    func start() async
    func pause() async
    func stop() async
}

public protocol AvailabilityChecking: Sendable {
    func report(settings: UserSettings) async -> AvailabilityReport
}
