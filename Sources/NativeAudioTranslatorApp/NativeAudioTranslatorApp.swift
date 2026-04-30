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

    private let runtime: NativeAudioTranslatorRuntime
    private let pipeline: NativeAudioTranslationPipeline
    private var commandTimer: Timer?
    private var lastCommand = ""

    init() {
        let settings = UserSettings(
            sourceLanguage: LanguageCode(rawValue: "en-US"),
            targetLanguage: LanguageCode(rawValue: "ru-RU"),
            processingMode: .preferOnDevice
        )
        let bootstrapReport = AvailabilityReport(
            captureStatus: .permissionRequired,
            speechStatus: .networkFallbackAvailable,
            translationStatus: .networkFallbackAvailable
        )
        let runtime = NativeAudioTranslatorAssembly(
            settings: settings,
            availabilityReport: bootstrapReport,
            adapterMode: .liveApple
        ).makeRuntime()

        self.runtime = runtime
        self.pipeline = NativeAudioTranslationPipeline(runtime: runtime)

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
                let report = await runtime.availabilityChecker.report(settings: settings)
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

    func prepare() {
        Task {
            do {
                Self.appendRuntimeLog("prepare.begin")
                try await pipeline.prepare()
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
                Self.appendRuntimeLog("start.begin")
                let sources = try await runtime.audioCapture.availableSources()
                Self.appendRuntimeLog("start.sources count=\(sources.count) ids=\(sources.map(\.id).joined(separator: ","))")
                guard let source = sources.first else {
                    status = "Нет доступных audio sources"
                    Self.appendRuntimeLog("start.noSources")
                    return
                }

                Self.appendRuntimeLog("start.selectedSource id=\(source.id) name=\(source.displayName)")
                LiveStatusLog.clear()
                try await pipeline.start(source: source)
                isRunning = true
                status = "Слушаем \(Self.languageTitle(selectedSourceLanguage, in: Self.sourceLanguageOptions)) -> \(Self.languageTitle(selectedTargetLanguage, in: Self.targetLanguageOptions))"
                Self.appendRuntimeLog("start.done source=\(source.id)")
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
            isRunning = false
            status = "Остановлено"
            Self.appendRuntimeLog("stop.done")
        }
    }

    private func saveLanguageSettings() {
        Task {
            do {
                var settings = try await runtime.settingsStore.load()
                settings.sourceLanguage = LanguageCode(rawValue: selectedSourceLanguage)
                settings.targetLanguage = LanguageCode(rawValue: selectedTargetLanguage)
                try await runtime.settingsStore.save(settings)
                Self.appendRuntimeLog("settings.languages source=\(selectedSourceLanguage) target=\(selectedTargetLanguage)")
                refreshStatus()
            } catch {
                status = Self.userFacingError(prefix: "Не удалось сохранить языки", error: error)
            }
        }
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

        switch command {
        case "prepare":
            prepare()
        case "start":
            start()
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
