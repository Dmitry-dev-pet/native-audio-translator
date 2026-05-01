public struct NativeAudioTranslatorAssembly: Sendable {
    public enum AdapterMode: Sendable {
        case stub
        case liveApple
    }

    public var settings: UserSettings
    public var availabilityReport: AvailabilityReport
    public var stabilizationConfig: StabilizationConfig
    public var overlayConfig: OverlayPresentationConfig
    public var translationCacheConfig: TranslationCacheConfig
    public var permissionManager: any PermissionManaging
    public var adapterMode: AdapterMode

    public init(
        settings: UserSettings,
        availabilityReport: AvailabilityReport,
        stabilizationConfig: StabilizationConfig = StabilizationConfig(),
        overlayConfig: OverlayPresentationConfig = OverlayPresentationConfig(),
        translationCacheConfig: TranslationCacheConfig = TranslationCacheConfig(),
        permissionManager: (any PermissionManaging)? = nil,
        adapterMode: AdapterMode = .stub
    ) {
        self.settings = settings
        self.availabilityReport = availabilityReport
        self.stabilizationConfig = stabilizationConfig
        self.overlayConfig = overlayConfig
        self.translationCacheConfig = translationCacheConfig
        self.permissionManager = permissionManager ?? Self.defaultPermissionManager(for: adapterMode)
        self.adapterMode = adapterMode
    }

    public func makeRuntime() -> NativeAudioTranslatorRuntime {
        let settingsStore = InMemorySettingsStore(settings: settings)
        let sessionStore = InMemorySessionStore()
        let availabilityChecker: any AvailabilityChecking = switch adapterMode {
        case .stub:
            StaticAvailabilityChecker(availabilityReport: availabilityReport)
        case .liveApple:
            AppleAvailabilityChecker()
        }

        return NativeAudioTranslatorRuntime(
            sessionController: SessionController(
                settingsStore: settingsStore,
                availabilityChecker: availabilityChecker,
                eventLogger: sessionStore
            ),
            audioCapture: SystemAudioCapture(backend: audioBackend()),
            audioFrameConverter: PassthroughAudioFrameConverter(),
            speechEngine: speechEngine(),
            transcriptStabilizer: TranscriptStabilizer(config: stabilizationConfig),
            translationEngine: AppleTranslationEngine(),
            translationCache: TranslationCache(config: translationCacheConfig),
            overlayPresenter: OverlayPresenter(config: overlayConfig),
            overlayWindowController: overlayWindowController(),
            settingsStore: settingsStore,
            sessionStore: sessionStore,
            availabilityChecker: availabilityChecker,
            permissionManager: permissionManager
        )
    }

    public func makeVideoOCRRuntime() -> VideoOCRTranslationRuntime {
        let settingsStore = InMemorySettingsStore(settings: settings)
        let sessionStore = InMemorySessionStore()
        let availabilityChecker: any AvailabilityChecking = switch adapterMode {
        case .stub:
            StaticAvailabilityChecker(availabilityReport: availabilityReport)
        case .liveApple:
            AppleAvailabilityChecker()
        }

        return VideoOCRTranslationRuntime(
            sessionController: SessionController(
                settingsStore: settingsStore,
                availabilityChecker: availabilityChecker,
                eventLogger: sessionStore
            ),
            videoCapture: videoCapture(),
            ocrEngine: ocrEngine(),
            translationEngine: AppleTranslationEngine(),
            translationCache: TranslationCache(config: translationCacheConfig),
            overlayPresenter: OverlayPresenter(config: overlayConfig),
            overlayWindowController: overlayWindowController(),
            settingsStore: settingsStore,
            sessionStore: sessionStore
        )
    }

    private func audioBackend() -> any AudioCaptureBackend {
        switch adapterMode {
        case .stub:
            StubAudioCaptureBackend()
        case .liveApple:
            ScreenCaptureKitAudioCaptureBackend()
        }
    }

    private func speechEngine() -> any SpeechRecognizing {
        switch adapterMode {
        case .stub:
            StubSpeechEngine()
        case .liveApple:
            AppleSpeechEngine()
        }
    }

    private func videoCapture() -> any VideoCapturing {
        switch adapterMode {
        case .stub:
            StubVideoCapture()
        case .liveApple:
            ScreenCaptureKitVideoCaptureBackend()
        }
    }

    private func ocrEngine() -> any OCRRecognizing {
        switch adapterMode {
        case .stub:
            StubOCRRecognizer()
        case .liveApple:
            VisionOCRRecognizer()
        }
    }

    private func overlayWindowController() -> any OverlayWindowControlling {
        switch adapterMode {
        case .stub:
            OverlayWindowController()
        case .liveApple:
            AppKitOverlayWindowController()
        }
    }

    private static func defaultPermissionManager(for adapterMode: AdapterMode) -> any PermissionManaging {
        switch adapterMode {
        case .stub:
            StaticPermissionManager()
        case .liveApple:
            ApplePermissionManager()
        }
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
    public var overlayWindowController: any OverlayWindowControlling
    public var settingsStore: InMemorySettingsStore
    public var sessionStore: InMemorySessionStore
    public var availabilityChecker: any AvailabilityChecking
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
        overlayWindowController: any OverlayWindowControlling,
        settingsStore: InMemorySettingsStore,
        sessionStore: InMemorySessionStore,
        availabilityChecker: any AvailabilityChecking,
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
