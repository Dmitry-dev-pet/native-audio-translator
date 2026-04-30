public protocol SessionStoring: Sendable {
    func append(_ event: SessionEvent) async
    func append(segment: TranscriptSegment, translation: TranslationSegment?) async
}
