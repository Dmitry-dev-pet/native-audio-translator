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

                Button("Запросить разрешения") {
                    model.requestPermissions()
                }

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
            .frame(width: 260)
        }
    }
}

@MainActor
private final class MenuBarModel: ObservableObject {
    @Published var status = "Готово к настройке"
    @Published var isRunning = false

    private let runtime: NativeAudioTranslatorRuntime
    private let pipeline: NativeAudioTranslationPipeline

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
    }

    func requestPermissions() {
        Task {
            let screen = await runtime.permissionManager.requestScreenCaptureAccess()
            let speech = await runtime.permissionManager.requestSpeechRecognitionAccess()
            status = "Screen: \(screen ? "ok" : "нет"), Speech: \(speech)"
        }
    }

    func prepare() {
        Task {
            do {
                try await pipeline.prepare()
                status = "Сессия готова"
            } catch {
                status = "Prepare error: \(error.localizedDescription)"
            }
        }
    }

    func start() {
        Task {
            do {
                let sources = try await runtime.audioCapture.availableSources()
                guard let source = sources.first else {
                    status = "Нет доступных audio sources"
                    return
                }

                try await pipeline.start(source: source)
                isRunning = true
                status = "Слушаем: \(source.displayName)"
            } catch {
                status = "Start error: \(error.localizedDescription)"
            }
        }
    }

    func stop() {
        Task {
            await pipeline.stop()
            isRunning = false
            status = "Остановлено"
        }
    }
}
