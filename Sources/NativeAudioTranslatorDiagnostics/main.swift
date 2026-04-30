import Foundation
import NativeAudioTranslatorCore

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
    permissionManager: StaticPermissionManager(),
    adapterMode: .liveApple
).makeRuntime()

func printIssue(_ prefix: String, _ issue: AvailabilityIssue) {
    print("\(prefix): \(issue.code.rawValue) - \(issue.message)")
}

print("NativeAudioTranslator diagnostics")
print("sourceLanguage=\(settings.sourceLanguage.rawValue)")
print("targetLanguage=\(settings.targetLanguage.rawValue)")
print("processingMode=\(settings.processingMode.rawValue)")

let report = await runtime.availabilityChecker.report(settings: settings)
print("captureStatus=\(report.captureStatus)")
print("speechStatus=\(report.speechStatus)")
print("translationStatus=\(report.translationStatus)")
print("canStartSession=\(report.canStartSession)")

for issue in report.blockingIssues {
    printIssue("blocking", issue)
}

for issue in report.warnings {
    printIssue("warning", issue)
}

do {
    let sources = try await runtime.audioCapture.availableSources()
    print("audioSources.count=\(sources.count)")

    for source in sources {
        print("audioSource=\(source.id) \(source.displayName)")
    }
} catch {
    print("audioSources.error=\(error)")
}

print("diagnostics.done=true")
