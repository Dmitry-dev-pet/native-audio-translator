public actor InMemorySettingsStore: SettingsStoring {
    private var settings: UserSettings

    public init(settings: UserSettings) {
        self.settings = settings
    }

    public func load() async throws -> UserSettings {
        settings
    }

    public func save(_ settings: UserSettings) async throws {
        self.settings = settings
    }
}
