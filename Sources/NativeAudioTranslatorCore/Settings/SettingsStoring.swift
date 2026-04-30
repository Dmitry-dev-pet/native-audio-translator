public protocol SettingsStoring: Sendable {
    func load() async throws -> UserSettings
    func save(_ settings: UserSettings) async throws
}
