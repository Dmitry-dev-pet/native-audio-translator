public protocol Translating: Sendable {
    func availability(
        source: LanguageCode,
        target: LanguageCode,
        mode: ProcessingMode
    ) async -> TranslationAvailability

    func translate(
        _ segment: TranscriptSegment,
        target: LanguageCode
    ) async throws -> TranslationSegment
}
