import Foundation
import Translation

public struct AppleTranslationEngine: Translating {
    public init() {}

    public func availability(
        source: LanguageCode,
        target: LanguageCode,
        mode: ProcessingMode
    ) async -> TranslationAvailability {
        let availability = LanguageAvailability()
        let status = await availability.status(
            from: Locale.Language(identifier: source.rawValue),
            to: Locale.Language(identifier: target.rawValue)
        )

        switch status {
        case .installed:
            return .onDevice
        case .supported:
            if mode == .offlineOnly {
                return .unavailable(reason: "Translation language pack is not installed")
            }

            return .networkFallbackAvailable
        case .unsupported:
            return .unavailable(reason: "Unsupported language pair")
        @unknown default:
            return .unavailable(reason: "Unknown translation availability")
        }
    }

    public func translate(
        _ segment: TranscriptSegment,
        target: LanguageCode
    ) async throws -> TranslationSegment {
        guard segment.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw TranslationError.emptySourceText
        }

        let sourceLanguage = Locale.Language(identifier: segment.language.rawValue)
        let targetLanguage = Locale.Language(identifier: target.rawValue)
        let currentAvailability = await availability(
            source: segment.language,
            target: target,
            mode: .preferOnDevice
        )

        if case .unavailable = currentAvailability {
            throw TranslationError.unsupportedLanguagePair(source: segment.language, target: target)
        }

        guard #available(macOS 26.0, *) else {
            throw TranslationError.backendUnavailable("Programmatic TranslationSession requires macOS 26.0 or newer")
        }

        let session = TranslationSession(installedSource: sourceLanguage, target: targetLanguage)

        do {
            try await session.prepareTranslation()
            let response = try await session.translate(segment.sourceText)

            return TranslationSegment(
                sourceSegmentId: segment.id,
                sourceTimeBucket: segment.timeBucket,
                coveredTimeBuckets: segment.coveredTimeBuckets,
                translatedText: response.targetText,
                targetLanguage: target,
                createdAt: Date()
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw TranslationError.backendUnavailable(error.localizedDescription)
        }
    }
}
