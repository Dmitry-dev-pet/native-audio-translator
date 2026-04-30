import Foundation

public struct AppleTranslationEngine: Translating {
    public init() {}

    public func availability(
        source: LanguageCode,
        target: LanguageCode,
        mode: ProcessingMode
    ) async -> TranslationAvailability {
        .unavailable(reason: "Apple Translation backend is not implemented yet")
    }

    public func translate(
        _ segment: TranscriptSegment,
        target: LanguageCode
    ) async throws -> TranslationSegment {
        guard segment.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw TranslationError.emptySourceText
        }

        throw TranslationError.backendUnavailable("Apple Translation backend is not implemented yet")
    }
}
