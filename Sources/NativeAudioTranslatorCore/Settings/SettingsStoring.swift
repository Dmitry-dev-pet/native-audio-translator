public protocol SettingsStoring {
    func load() async throws -> UserSettings
    func save(_ settings: UserSettings) async throws
}
