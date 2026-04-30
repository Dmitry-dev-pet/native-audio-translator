public protocol SessionControlling {
    func prepare() async
    func start() async
    func pause() async
    func stop() async
}

public protocol AvailabilityChecking {
    func report(settings: UserSettings) async -> AvailabilityReport
}
