public struct NativeAudioTranslatorAssembly: Sendable {
    public var settings: UserSettings
    public var availabilityReport: AvailabilityReport
    public var stabilizationConfig: StabilizationConfig
    public var overlayConfig: OverlayPresentationConfig
    public var translationCacheConfig: TranslationCacheConfig
    public var permissionManager: any PermissionManaging

    public init(
        settings: UserSettings,
        availabilityReport: AvailabilityReport,
        stabilizationConfig: StabilizationConfig = StabilizationConfig(),
        overlayConfig: OverlayPresentationConfig = OverlayPresentationConfig(),
        translationCacheConfig: TranslationCacheConfig = TranslationCacheConfig(),
        permissionManager: any PermissionManaging = StaticPermissionManager()
    ) {
        self.settings = settings
        self.availabilityReport = availabilityReport
        self.stabilizationConfig = stabilizationConfig
        self.overlayConfig = overlayConfig
        self.translationCacheConfig = translationCacheConfig
        self.permissionManager = permissionManager
    }

    public func makeRuntime() -> NativeAudioTranslatorRuntime {
        let settingsStore = InMemorySettingsStore(settings: settings)
        let sessionStore = InMemorySessionStore()
        let availabilityChecker = StaticAvailabilityChecker(availabilityReport: availabilityReport)

        return NativeAudioTranslatorRuntime(
            sessionController: SessionController(
                settingsStore: settingsStore,
                availabilityChecker: availabilityChecker,
                eventLogger: sessionStore
            ),
            audioCapture: SystemAudioCapture(),
            audioFrameConverter: PassthroughAudioFrameConverter(),
            speechEngine: StubSpeechEngine(),
            transcriptStabilizer: TranscriptStabilizer(config: stabilizationConfig),
            translationEngine: AppleTranslationEngine(),
            translationCache: TranslationCache(config: translationCacheConfig),
            overlayPresenter: OverlayPresenter(config: overlayConfig),
            overlayWindowController: OverlayWindowController(),
            settingsStore: settingsStore,
            sessionStore: sessionStore,
            availabilityChecker: availabilityChecker,
            permissionManager: permissionManager
        )
    }
}

public struct NativeAudioTranslatorRuntime: Sendable {
    public var sessionController: SessionController
    public var audioCapture: SystemAudioCapture
    public var audioFrameConverter: PassthroughAudioFrameConverter
    public var speechEngine: any SpeechRecognizing
    public var transcriptStabilizer: TranscriptStabilizer
    public var translationEngine: AppleTranslationEngine
    public var translationCache: TranslationCache
    public var overlayPresenter: OverlayPresenter
    public var overlayWindowController: OverlayWindowController
    public var settingsStore: InMemorySettingsStore
    public var sessionStore: InMemorySessionStore
    public var availabilityChecker: StaticAvailabilityChecker
    public var permissionManager: any PermissionManaging

    public init(
        sessionController: SessionController,
        audioCapture: SystemAudioCapture,
        audioFrameConverter: PassthroughAudioFrameConverter,
        speechEngine: any SpeechRecognizing,
        transcriptStabilizer: TranscriptStabilizer,
        translationEngine: AppleTranslationEngine,
        translationCache: TranslationCache,
        overlayPresenter: OverlayPresenter,
        overlayWindowController: OverlayWindowController,
        settingsStore: InMemorySettingsStore,
        sessionStore: InMemorySessionStore,
        availabilityChecker: StaticAvailabilityChecker,
        permissionManager: any PermissionManaging
    ) {
        self.sessionController = sessionController
        self.audioCapture = audioCapture
        self.audioFrameConverter = audioFrameConverter
        self.speechEngine = speechEngine
        self.transcriptStabilizer = transcriptStabilizer
        self.translationEngine = translationEngine
        self.translationCache = translationCache
        self.overlayPresenter = overlayPresenter
        self.overlayWindowController = overlayWindowController
        self.settingsStore = settingsStore
        self.sessionStore = sessionStore
        self.availabilityChecker = availabilityChecker
        self.permissionManager = permissionManager
    }
}
