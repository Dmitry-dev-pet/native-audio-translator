import NativeAudioTranslatorCore
import SwiftUI

@main
struct NativeAudioTranslatorApp: App {
    @StateObject private var model = MenuBarModel()

    var body: some Scene {
        MenuBarExtra("Native Audio Translator", systemImage: "captions.bubble") {
            VStack(alignment: .leading, spacing: 10) {
                Text(model.status)
                    .font(.headline)

                if model.liveSource.isEmpty == false || model.liveTranslation.isEmpty == false {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.liveState)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if model.liveSource.isEmpty == false {
                            Text(model.liveSource)
                                .font(.caption)
                                .lineLimit(3)
                        }

                        if model.liveTranslation.isEmpty == false {
                            Text(model.liveTranslation)
                                .font(.body.weight(.semibold))
                                .lineLimit(4)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                Divider()

                Picker(
                    "Режим",
                    selection: Binding(
                        get: { model.selectedSubtitleSourceKind },
                        set: { model.setSubtitleSourceKind($0) }
                    )
                ) {
                    Text("Аудио").tag(SubtitleSourceKind.audioSpeech.rawValue)
                    Text("Видео/OCR").tag(SubtitleSourceKind.videoOCR.rawValue)
                }
                .disabled(model.isRunning)

                Picker(
                    "Речь",
                    selection: Binding(
                        get: { model.selectedSourceLanguage },
                        set: { model.setSourceLanguage($0) }
                    )
                ) {
                    ForEach(MenuBarModel.sourceLanguageOptions) { option in
                        Text(option.title).tag(option.code)
                    }
                }
                .disabled(model.isRunning)

                Picker(
                    "Перевод",
                    selection: Binding(
                        get: { model.selectedTargetLanguage },
                        set: { model.setTargetLanguage($0) }
                    )
                ) {
                    ForEach(MenuBarModel.targetLanguageOptions) { option in
                        Text(option.title).tag(option.code)
                    }
                }
                .disabled(model.isRunning)

                Divider()

                Button("Проверить статус") {
                    model.refreshStatus()
                }

                Button("Запросить разрешения") {
                    model.requestPermissions()
                }

                Button("Открыть Screen Recording") {
                    model.openScreenRecordingSettings()
                }

                Button("Открыть Speech Recognition") {
                    model.openSpeechRecognitionSettings()
                }

                Button("Выбрать OCR-зону") {
                    model.selectOCRRegion()
                }

                Toggle(
                    "Показывать рамку OCR-зоны",
                    isOn: Binding(
                        get: { model.isOCRRegionMarkerVisible },
                        set: { model.setOCRRegionMarkerVisible($0) }
                    )
                )

                Divider()

                Button("Подготовить") {
                    model.prepare()
                }

                Button("Старт") {
                    model.start()
                }
                .disabled(model.isRunning)

                Button("Стоп") {
                    model.stop()
                }
                .disabled(model.isRunning == false)

                Divider()

                Button("Выйти") {
                    NSApplication.shared.terminate(nil)
                }
            }
            .padding(12)
            .frame(width: 340)
        }
    }
}

@MainActor
private final class MenuBarModel: ObservableObject {
    struct LanguageOption: Identifiable {
        var code: String
        var title: String

        var id: String { code }
    }

    static let sourceLanguageOptions = [
        LanguageOption(code: "en-US", title: "English (US)"),
        LanguageOption(code: "en-GB", title: "English (UK)"),
        LanguageOption(code: "es-ES", title: "Español"),
        LanguageOption(code: "fr-FR", title: "Français"),
        LanguageOption(code: "de-DE", title: "Deutsch"),
        LanguageOption(code: "it-IT", title: "Italiano")
    ]

    static let targetLanguageOptions = [
        LanguageOption(code: "ru-RU", title: "Русский"),
        LanguageOption(code: "en-US", title: "English"),
        LanguageOption(code: "es-ES", title: "Español"),
        LanguageOption(code: "fr-FR", title: "Français"),
        LanguageOption(code: "de-DE", title: "Deutsch"),
        LanguageOption(code: "it-IT", title: "Italiano")
    ]

    @Published var status = "Готово к настройке"
    @Published var isRunning = false
    @Published var liveState = ""
    @Published var liveSource = ""
    @Published var liveTranslation = ""
    @Published var selectedSourceLanguage = "en-US"
    @Published var selectedTargetLanguage = "ru-RU"
    @Published var selectedSubtitleSourceKind = SubtitleSourceKind.audioSpeech.rawValue
    @Published var isOCRRegionMarkerVisible = true

    private let runtime: NativeAudioTranslatorRuntime
    private let pipeline: NativeAudioTranslationPipeline
    private let videoRuntime: VideoOCRTranslationRuntime
    private let videoPipeline: VideoOCRTranslationPipeline
    private let ocrRegionSelectionController = OCRRegionSelectionController()
    private var commandTimer: Timer?
    private var lastCommand = ""

    init() {
        let savedOCRRegion = Self.loadSavedOCRRegion()
        let savedMarkerVisibility = Self.loadOCRRegionMarkerVisibility()
        let settings = UserSettings(
            sourceLanguage: LanguageCode(rawValue: "en-US"),
            targetLanguage: LanguageCode(rawValue: "ru-RU"),
            subtitleSourceKind: savedOCRRegion == nil ? .audioSpeech : .videoOCR,
            processingMode: .preferOnDevice,
            videoOCRRegion: savedOCRRegion
        )
        let bootstrapReport = AvailabilityReport(
            captureStatus: .permissionRequired,
            speechStatus: .networkFallbackAvailable,
            translationStatus: .networkFallbackAvailable
        )
        let assembly = NativeAudioTranslatorAssembly(
            settings: settings,
            availabilityReport: bootstrapReport,
            adapterMode: .liveApple
        )
        let runtime = assembly.makeRuntime()
        let videoRuntime = assembly.makeVideoOCRRuntime()

        self.runtime = runtime
        self.pipeline = NativeAudioTranslationPipeline(runtime: runtime)
        self.videoRuntime = videoRuntime
        self.videoPipeline = VideoOCRTranslationPipeline(runtime: videoRuntime)
        self.isOCRRegionMarkerVisible = savedMarkerVisibility

        if let savedOCRRegion, savedMarkerVisibility {
            ocrRegionSelectionController.showMarker(for: savedOCRRegion)
        }

        refreshStatus()
        startCommandWatcher()
    }

    func requestPermissions() {
        Task {
            Self.appendRuntimeLog("requestPermissions.begin")
            let screen = await runtime.permissionManager.requestScreenCaptureAccess()
            let speech = await runtime.permissionManager.requestSpeechRecognitionAccess()
            status = "Screen: \(screen ? "ok" : "нет"), Speech: \(speech)"
            Self.appendRuntimeLog("requestPermissions.done screen=\(screen) speech=\(speech)")
        }
    }

    func refreshStatus() {
        Task {
            do {
                let settings = try await runtime.settingsStore.load()
                selectedSourceLanguage = settings.sourceLanguage.rawValue
                selectedTargetLanguage = settings.targetLanguage.rawValue
                selectedSubtitleSourceKind = settings.subtitleSourceKind.rawValue
                let report = await runtime.availabilityChecker.report(settings: activeSettings(from: settings))
                Self.writeStatusLog(report)
                status = Self.describe(report)
            } catch {
                Self.writeStatusLog(error: error)
                status = Self.userFacingError(prefix: "Не удалось проверить статус", error: error)
            }
        }
    }

    func setSourceLanguage(_ code: String) {
        guard selectedSourceLanguage != code else {
            return
        }

        selectedSourceLanguage = code
        saveLanguageSettings()
    }

    func setSubtitleSourceKind(_ rawValue: String) {
        guard selectedSubtitleSourceKind != rawValue else {
            return
        }

        selectedSubtitleSourceKind = rawValue
        saveLanguageSettings()
    }

    func setTargetLanguage(_ code: String) {
        guard selectedTargetLanguage != code else {
            return
        }

        selectedTargetLanguage = code
        saveLanguageSettings()
    }

    func openScreenRecordingSettings() {
        openSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }

    func openSpeechRecognitionSettings() {
        openSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
    }

    func selectOCRRegion() {
        status = "Выделите область субтитров мышкой"
        Self.appendRuntimeLog("ocrRegion.selection.begin")

        Task {
            if isRunning {
                await pipeline.stop()
                await videoPipeline.stop()
                isRunning = false
                Self.appendRuntimeLog("ocrRegion.selection.stoppedActiveSession")
            }

            ocrRegionSelectionController.beginSelection { [weak self] region in
                guard let self else {
                    return
                }

                Task { @MainActor in
                    guard let region else {
                        self.status = "Выбор OCR-зоны отменён"
                        Self.appendRuntimeLog("ocrRegion.selection.cancelled")
                        return
                    }

                    do {
                        try await self.saveOCRRegion(region)
                        self.selectedSubtitleSourceKind = SubtitleSourceKind.videoOCR.rawValue
                        self.status = "OCR-зона выбрана: \(Self.describe(region))"
                        Self.appendRuntimeLog("ocrRegion.selection.done \(Self.describe(region))")
                    } catch {
                        self.status = Self.userFacingError(prefix: "Не удалось сохранить OCR-зону", error: error)
                        Self.appendRuntimeLog("ocrRegion.selection.error \(error)")
                    }
                }
            }
        }
    }

    func setOCRRegionMarkerVisible(_ isVisible: Bool) {
        isOCRRegionMarkerVisible = isVisible
        Self.persistOCRRegionMarkerVisibility(isVisible)

        if isVisible {
            Task {
                if let region = try? await runtime.settingsStore.load().videoOCRRegion {
                    ocrRegionSelectionController.showMarker(for: region)
                    status = "Рамка OCR-зоны показана"
                    Self.appendRuntimeLog("ocrRegion.marker.visibility shown")
                } else {
                    status = "OCR-зона ещё не выбрана"
                    Self.appendRuntimeLog("ocrRegion.marker.visibility.noRegion")
                }
            }
        } else {
            ocrRegionSelectionController.hideMarker()
            status = "Рамка OCR-зоны скрыта"
            Self.appendRuntimeLog("ocrRegion.marker.visibility hidden")
        }
    }

    func prepare() {
        Task {
            do {
                Self.appendRuntimeLog("prepare.begin")
                if selectedSourceKind == .videoOCR {
                    try await videoPipeline.prepare()
                } else {
                    try await pipeline.prepare()
                }
                status = "Сессия готова"
                Self.appendRuntimeLog("prepare.done")
            } catch {
                status = Self.userFacingError(prefix: "Не удалось подготовить сессию", error: error)
                Self.appendRuntimeLog("prepare.error \(error)")
            }
        }
    }

    func start() {
        Task {
            do {
                LiveStatusLog.clear()
                try await persistCurrentSettings()
                switch selectedSourceKind {
                case .videoOCR:
                    try await startVideoOCR()
                default:
                    try await startAudioSpeech()
                }
            } catch {
                status = Self.userFacingError(prefix: "Не удалось стартовать", error: error)
                Self.appendRuntimeLog("start.error \(error)")
            }
        }
    }

    func stop() {
        Task {
            Self.appendRuntimeLog("stop.begin")
            await pipeline.stop()
            await videoPipeline.stop()
            isRunning = false
            status = "Остановлено"
            Self.appendRuntimeLog("stop.done")
        }
    }

    private func startAudioSpeech() async throws {
        Self.appendRuntimeLog("start.audio.begin")
        let sources = try await runtime.audioCapture.availableSources()
        Self.appendRuntimeLog("start.audio.sources count=\(sources.count) ids=\(sources.map(\.id).joined(separator: ","))")
        guard let source = sources.first else {
            status = "Нет доступных audio sources"
            Self.appendRuntimeLog("start.audio.noSources")
            return
        }

        Self.appendRuntimeLog("start.audio.selectedSource id=\(source.id) name=\(source.displayName)")
        try await pipeline.start(source: source)
        isRunning = true
        status = "Слушаем аудио \(Self.languageTitle(selectedSourceLanguage, in: Self.sourceLanguageOptions)) -> \(Self.languageTitle(selectedTargetLanguage, in: Self.targetLanguageOptions))"
        Self.appendRuntimeLog("start.audio.done source=\(source.id)")
    }

    private func startVideoOCR() async throws {
        Self.appendRuntimeLog("start.videoOCR.begin")
        let sources = try await videoRuntime.videoCapture.availableSources()
        Self.appendRuntimeLog("start.videoOCR.sources count=\(sources.count) ids=\(sources.map(\.id).joined(separator: ","))")
        guard let source = sources.first else {
            status = "Нет доступных video sources"
            Self.appendRuntimeLog("start.videoOCR.noSources")
            return
        }

        Self.appendRuntimeLog("start.videoOCR.selectedSource id=\(source.id) name=\(source.name)")
        try await videoPipeline.start(source: source)
        isRunning = true
        status = "Читаем видео/OCR \(Self.languageTitle(selectedSourceLanguage, in: Self.sourceLanguageOptions)) -> \(Self.languageTitle(selectedTargetLanguage, in: Self.targetLanguageOptions))"
        Self.appendRuntimeLog("start.videoOCR.done source=\(source.id)")
    }

    private func saveLanguageSettings() {
        Task {
            do {
                try await persistCurrentSettings()
                Self.appendRuntimeLog("settings.updated source=\(selectedSourceLanguage) target=\(selectedTargetLanguage) mode=\(selectedSourceKind.rawValue)")
                refreshStatus()
            } catch {
                status = Self.userFacingError(prefix: "Не удалось сохранить языки", error: error)
            }
        }
    }

    private func saveOCRRegion(_ region: VideoOCRRegion) async throws {
        var settings = try await runtime.settingsStore.load()
        settings.videoOCRRegion = region
        settings.subtitleSourceKind = .videoOCR
        try await runtime.settingsStore.save(settings)

        var videoSettings = try await videoRuntime.settingsStore.load()
        videoSettings.videoOCRRegion = region
        videoSettings.subtitleSourceKind = .videoOCR
        try await videoRuntime.settingsStore.save(videoSettings)

        try Self.persist(region)
        if isOCRRegionMarkerVisible {
            ocrRegionSelectionController.showMarker(for: region)
        } else {
            ocrRegionSelectionController.hideMarker()
        }
    }

    private func persistCurrentSettings() async throws {
        var settings = try await runtime.settingsStore.load()
        let existingRegion = settings.videoOCRRegion
        settings.sourceLanguage = LanguageCode(rawValue: selectedSourceLanguage)
        settings.targetLanguage = LanguageCode(rawValue: selectedTargetLanguage)
        settings.subtitleSourceKind = selectedSourceKind
        settings.videoOCRRegion = existingRegion
        try await runtime.settingsStore.save(settings)

        var videoSettings = try await videoRuntime.settingsStore.load()
        let existingVideoRegion = videoSettings.videoOCRRegion
        videoSettings.sourceLanguage = settings.sourceLanguage
        videoSettings.targetLanguage = settings.targetLanguage
        videoSettings.processingMode = settings.processingMode
        videoSettings.subtitleSourceKind = selectedSourceKind
        videoSettings.videoOCRRegion = existingVideoRegion ?? existingRegion
        try await videoRuntime.settingsStore.save(videoSettings)
    }

    private var selectedSourceKind: SubtitleSourceKind {
        SubtitleSourceKind(rawValue: selectedSubtitleSourceKind) ?? .audioSpeech
    }

    private func activeSettings(from settings: UserSettings) -> UserSettings {
        var settings = settings
        settings.subtitleSourceKind = selectedSourceKind
        return settings
    }

    private func startCommandWatcher() {
        commandTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollCommandFile()
                self?.pollLiveStatus()
            }
        }
    }

    private func pollCommandFile() {
        let url = URL(fileURLWithPath: "/tmp/native-audio-translator-command")
        guard let command = try? String(contentsOf: url, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
            command.isEmpty == false,
            command != lastCommand
        else {
            return
        }

        lastCommand = command
        Self.appendRuntimeLog("command.received \(command)")
        try? "".write(to: url, atomically: true, encoding: .utf8)

        switch command {
        case "prepare":
            prepare()
        case "start":
            start()
        case "start-audio":
            selectedSubtitleSourceKind = SubtitleSourceKind.audioSpeech.rawValue
            saveLanguageSettings()
            start()
        case "start-video", "start-ocr":
            selectedSubtitleSourceKind = SubtitleSourceKind.videoOCR.rawValue
            saveLanguageSettings()
            start()
        case "select-region", "select-ocr-region":
            selectedSubtitleSourceKind = SubtitleSourceKind.videoOCR.rawValue
            selectOCRRegion()
        case "show-region-marker":
            setOCRRegionMarkerVisible(true)
        case "hide-region-marker":
            setOCRRegionMarkerVisible(false)
        case "mode-audio":
            selectedSubtitleSourceKind = SubtitleSourceKind.audioSpeech.rawValue
            saveLanguageSettings()
        case "mode-video", "mode-ocr":
            selectedSubtitleSourceKind = SubtitleSourceKind.videoOCR.rawValue
            saveLanguageSettings()
        case "stop":
            stop()
        case "status":
            refreshStatus()
        default:
            Self.appendRuntimeLog("command.unknown \(command)")
        }
    }

    private func pollLiveStatus() {
        let url = URL(fileURLWithPath: LiveStatusLog.path)
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        else {
            liveState = ""
            liveSource = ""
            liveTranslation = ""
            return
        }

        let values = Dictionary(uniqueKeysWithValues: text
            .split(separator: "\n")
            .compactMap { line -> (String, String)? in
                guard let separator = line.firstIndex(of: "=") else {
                    return nil
                }

                let key = String(line[..<separator])
                let value = String(line[line.index(after: separator)...])
                return (key, Self.unescape(value))
            })

        liveState = Self.describeLiveState(values["state"] ?? "")
        liveSource = values["source"] ?? ""
        liveTranslation = values["translation"] ?? ""
    }

    private func openSettings(_ rawURL: String) {
        guard let url = URL(string: rawURL) else {
            return
        }

        NSWorkspace.shared.open(url)
    }

    private static func describe(_ report: AvailabilityReport) -> String {
        if let firstBlocking = report.blockingIssues.first {
            return "Блокер: \(localizedIssue(firstBlocking))."
        }

        if report.warnings.isEmpty == false {
            let warnings = report.warnings.map(localizedIssue).joined(separator: "; ")
            return "Можно стартовать. \(warnings)"
        }

        return "Готово: системный звук и речь доступны"
    }

    private static func describeLiveState(_ state: String) -> String {
        switch state {
        case "partial":
            return "Слушаю"
        case "stabilizing":
            return "Стабилизирую текст"
        case "finalized":
            return "Перевожу"
        case "translated":
            return "Переведено"
        case "warning":
            return "Нужно внимание"
        default:
            return state
        }
    }

    private static func unescape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static func languageTitle(_ code: String, in options: [LanguageOption]) -> String {
        options.first { $0.code == code }?.title ?? code
    }

    private static func describe(_ region: VideoOCRRegion) -> String {
        let rect = region.normalizedRect
        return "\(region.sourceId) x=\(Int(rect.minX * 100))% y=\(Int(rect.minY * 100))% w=\(Int(rect.width * 100))% h=\(Int(rect.height * 100))%"
    }

    private static var persistedOCRRegionURL: URL {
        URL(fileURLWithPath: "/tmp/native-audio-translator-ocr-region.txt")
    }

    private static var persistedOCRRegionMarkerVisibilityURL: URL {
        URL(fileURLWithPath: "/tmp/native-audio-translator-ocr-region-marker-visible.txt")
    }

    private static func persist(_ region: VideoOCRRegion) throws {
        let rect = region.normalizedRect
        let text = [
            region.sourceId,
            "\(rect.origin.x)",
            "\(rect.origin.y)",
            "\(rect.width)",
            "\(rect.height)"
        ].joined(separator: "\n") + "\n"

        try text.write(to: persistedOCRRegionURL, atomically: true, encoding: .utf8)
    }

    private static func loadSavedOCRRegion() -> VideoOCRRegion? {
        guard let text = try? String(contentsOf: persistedOCRRegionURL, encoding: .utf8) else {
            return nil
        }

        let lines = text
            .split(separator: "\n")
            .map(String.init)

        guard lines.count >= 5,
              let x = Double(lines[1]),
              let y = Double(lines[2]),
              let width = Double(lines[3]),
              let height = Double(lines[4])
        else {
            return nil
        }

        return VideoOCRRegion(
            sourceId: lines[0],
            normalizedRect: CGRect(x: x, y: y, width: width, height: height)
        )
    }

    private static func persistOCRRegionMarkerVisibility(_ isVisible: Bool) {
        try? (isVisible ? "true\n" : "false\n").write(
            to: persistedOCRRegionMarkerVisibilityURL,
            atomically: true,
            encoding: .utf8
        )
    }

    private static func loadOCRRegionMarkerVisibility() -> Bool {
        guard let text = try? String(contentsOf: persistedOCRRegionMarkerVisibilityURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        else {
            return true
        }

        return text != "false" && text != "0" && text != "no"
    }

    private static func localizedIssue(_ issue: AvailabilityIssue) -> String {
        switch issue.code {
        case .screenCapturePermissionMissing:
            return "нужно разрешить Screen Recording"
        case .speechPermissionMissing:
            return "нужно разрешить Speech Recognition"
        case .onDeviceSpeechMissing:
            return "локальная модель речи не найдена, возможна сеть"
        case .translationPackMissing:
            return "локальный пакет перевода не скачан, возможен сетевой fallback"
        case .unsupportedLanguagePair:
            return "эта языковая пара пока не поддерживается"
        case .unsupportedSystemVersion:
            return "нужна более новая macOS для Apple Translation"
        case .captureUnavailable:
            return "системный аудиозахват недоступен"
        }
    }

    private static func userFacingError(prefix: String, error: Error) -> String {
        if let error = error as? SpeechRecognitionError {
            return "\(prefix): \(describeSpeechError(error))"
        }

        if let error = error as? AudioCaptureError {
            return "\(prefix): \(describeAudioError(error))"
        }

        if let error = error as? VideoCaptureError {
            return "\(prefix): \(describeVideoError(error))"
        }

        if let error = error as? OCRError {
            return "\(prefix): \(describeOCRError(error))"
        }

        if let error = error as? NativeAudioTranslationPipelineError {
            return "\(prefix): \(describePipelineError(error))"
        }

        if let error = error as? TranslationError {
            return "\(prefix): \(describeTranslationError(error))"
        }

        return "\(prefix): \(error.localizedDescription)"
    }

    private static func describeSpeechError(_ error: SpeechRecognitionError) -> String {
        switch error {
        case .permissionMissing:
            return "нет разрешения Speech Recognition"
        case let .unsupportedLanguage(language):
            return "язык речи \(language.rawValue) не поддерживается"
        case let .onDeviceRecognitionUnavailable(language):
            return "для \(language.rawValue) не скачана локальная модель речи"
        case .recognitionNotStarted:
            return "распознавание ещё не запущено"
        case let .backendUnavailable(message):
            return "движок речи недоступен: \(message)"
        }
    }

    private static func describeAudioError(_ error: AudioCaptureError) -> String {
        switch error {
        case .backendUnavailable:
            return "ScreenCaptureKit недоступен или нет Screen Recording"
        case let .sourceUnavailable(source):
            return "источник \(source.displayName) недоступен"
        case .unsupportedFormat:
            return "формат аудио пока не поддерживается"
        }
    }

    private static func describeVideoError(_ error: VideoCaptureError) -> String {
        switch error {
        case let .backendUnavailable(message):
            return "видеозахват недоступен: \(message)"
        case let .sourceUnavailable(source):
            return "видеоисточник \(source.name) недоступен"
        case .frameDecodeFailed:
            return "не удалось декодировать кадр экрана"
        }
    }

    private static func describeOCRError(_ error: OCRError) -> String {
        switch error {
        case .missingImageBuffer:
            return "в кадре нет изображения для OCR"
        case let .backendUnavailable(message):
            return "OCR недоступен: \(message)"
        }
    }

    private static func describePipelineError(_ error: NativeAudioTranslationPipelineError) -> String {
        switch error {
        case let .unsupportedSubtitleSourceKind(kind):
            return "этот pipeline не поддерживает режим \(kind.rawValue)"
        }
    }

    private static func describeTranslationError(_ error: TranslationError) -> String {
        switch error {
        case let .backendUnavailable(message):
            return "перевод недоступен: \(message)"
        case let .unsupportedLanguagePair(source, target):
            return "пара \(source.rawValue) -> \(target.rawValue) не поддерживается"
        case .emptySourceText:
            return "нет текста для перевода"
        }
    }

    private static func writeStatusLog(_ report: AvailabilityReport) {
        let lines = [
            "captureStatus=\(report.captureStatus)",
            "speechStatus=\(report.speechStatus)",
            "translationStatus=\(report.translationStatus)",
            "canStartSession=\(report.canStartSession)",
            "blocking=\(report.blockingIssues.map(\.code.rawValue).joined(separator: ","))",
            "warnings=\(report.warnings.map(\.code.rawValue).joined(separator: ","))"
        ]
        let text = lines.joined(separator: "\n") + "\n"
        try? text.write(
            to: URL(fileURLWithPath: "/tmp/native-audio-translator-app-status.log"),
            atomically: true,
            encoding: .utf8
        )
    }

    private static func writeStatusLog(error: Error) {
        let text = "statusError=\(error.localizedDescription)\n"
        try? text.write(
            to: URL(fileURLWithPath: "/tmp/native-audio-translator-app-status.log"),
            atomically: true,
            encoding: .utf8
        )
    }

    private static func appendRuntimeLog(_ message: String) {
        RuntimeLog.append(message)
    }
}
